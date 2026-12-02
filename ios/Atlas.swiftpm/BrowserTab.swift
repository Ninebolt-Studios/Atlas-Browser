import SwiftUI
import WebKit
import Combine

/// One browser tab: wraps a WKWebView and publishes its state to SwiftUI.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let isPrivate: Bool
    let webView: WKWebView
    weak var store: BrowserStore?

    @Published var title = ""
    @Published var url: URL?
    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var snapshot: UIImage?
    @Published var prefersDesktop = false
    @Published var loadError: LoadError?
    @Published var isAsleep = false
    @Published private(set) var zoom: CGFloat = 1
    @Published var isPickingElement = false
    @Published var readerArticle: ReaderArticle?
    @Published var readerUnavailable = false

    /// The tab whose link opened this one; Back returns there.
    weak var opener: BrowserTab?
    var lastViewed = Date()

    /// A restored tab doesn't load until it is opened, to keep launch fast.
    private var pendingURL: URL?
    /// A sleeping tab keeps its back/forward list and scroll spot here instead of a live page.
    private var sleepingState: Any?

    init(configuration: WKWebViewConfiguration,
         isPrivate: Bool,
         store: BrowserStore?,
         restoring restoredURL: URL? = nil,
         restoredTitle: String = "") {
        self.isPrivate = isPrivate
        self.store = store
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isFindInteractionEnabled = true
        webView.backgroundColor = .systemBackground

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        // Mirror the web view's state. While a tab sleeps, its blank stand-in page is ignored.
        webView.publisher(for: \.title)
            .filter { [weak self] _ in self?.isAsleep == false }
            .map { $0 ?? "" }
            .removeDuplicates()
            .assign(to: &$title)
        webView.publisher(for: \.url)
            .filter { [weak self] _ in self?.isAsleep == false }
            .removeDuplicates()
            .assign(to: &$url)
        webView.publisher(for: \.estimatedProgress)
            .filter { [weak self] _ in self?.isAsleep == false }
            .throttle(for: .milliseconds(80), scheduler: RunLoop.main, latest: true)
            .assign(to: &$progress)
        webView.publisher(for: \.isLoading)
            .filter { [weak self] _ in self?.isAsleep == false }
            .removeDuplicates()
            .assign(to: &$isLoading)
        webView.publisher(for: \.canGoBack)
            .filter { [weak self] _ in self?.isAsleep == false }
            .removeDuplicates()
            .assign(to: &$canGoBack)
        webView.publisher(for: \.canGoForward)
            .filter { [weak self] _ in self?.isAsleep == false }
            .removeDuplicates()
            .assign(to: &$canGoForward)

        if let restoredURL {
            pendingURL = restoredURL
            url = restoredURL
            title = restoredTitle
        }
    }

    // MARK: Display

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let url { return url.displayHost }
        return isPrivate ? "Private Tab" : "New Tab"
    }

    // MARK: Actions

    func activate() {
        lastViewed = .now
        if isAsleep {
            wake()
        } else if let pending = pendingURL {
            pendingURL = nil
            webView.load(URLRequest(url: pending))
        }
    }

    func load(_ url: URL) {
        if isAsleep { isAsleep = false; sleepingState = nil }
        pendingURL = nil
        loadError = nil
        webView.load(URLRequest(url: url))
    }

    /// Back goes back in this tab, or, on the first page of a tab a link opened, closes it and returns to where it came from.
    var canGoBackOrClose: Bool { canGoBack || opener != nil }

    func goBack() {
        if canGoBack {
            webView.goBack()
        } else if opener != nil {
            store?.close(self)
        }
    }

    func goForward() { webView.goForward() }

    // MARK: Sleeping tabs

    /// Gives back the page's memory but keeps its history, scroll position and preview.
    func sleep() {
        guard !isAsleep, pendingURL == nil, url != nil, !isPickingElement else { return }
        sleepingState = webView.interactionState
        isAsleep = true
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func wake() {
        isAsleep = false
        if let state = sleepingState {
            webView.interactionState = state
        } else if let url {
            webView.load(URLRequest(url: url))
        }
        sleepingState = nil
    }

    // MARK: Page zoom (remembered per site)

    func applyZoom() {
        zoom = store?.zoom(for: webView.url ?? url) ?? 1
        webView.pageZoom = zoom
    }

    func setZoom(_ zoom: CGFloat) {
        guard let url else { return }
        store?.setZoom(zoom, for: url)
        self.zoom = zoom
        webView.pageZoom = zoom
    }

    // MARK: Hide anything

    func pickElementToHide() {
        guard url != nil, !isPickingElement else { return }
        isPickingElement = true
        Task {
            let result = try? await webView.callAsyncJavaScript(
                PageScripts.pickElementToHide, arguments: [:], in: nil, contentWorld: .defaultClient)
            isPickingElement = false
            if let selector = result as? String, !selector.isEmpty, let url {
                store?.hideElement(selector, on: url)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }
    }

    func cancelPicking() {
        Task {
            _ = try? await webView.callAsyncJavaScript(
                PageScripts.cancelPick, arguments: [:], in: nil, contentWorld: .defaultClient)
            isPickingElement = false
        }
    }

    // MARK: Reader

    func openReader() {
        guard let url else { return }
        Task {
            let result = try? await webView.callAsyncJavaScript(
                PageScripts.extractArticle, arguments: [:], in: nil, contentWorld: .defaultClient)
            if let dict = result as? [String: Any], let html = dict["html"] as? String, !html.isEmpty {
                readerArticle = ReaderArticle(
                    title: dict["title"] as? String ?? title,
                    byline: dict["byline"] as? String ?? url.displayHost,
                    html: html,
                    url: url
                )
            } else {
                readerUnavailable = true
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    func reload() {
        if let pending = pendingURL {
            load(pending)
        } else if let failed = loadError?.url, webView.url == nil {
            load(failed)
        } else {
            webView.reload()
        }
    }

    func reloadOrStop() {
        isLoading ? webView.stopLoading() : reload()
    }

    func toggleDesktopSite() {
        prefersDesktop.toggle()
        webView.reload()
    }

    func showFind() {
        guard url != nil else { return }
        webView.findInteraction?.presentFindNavigator(showingReplace: false)
    }

    func updateSnapshot() {
        guard url != nil, webView.window != nil else { return }
        // Small previews keep the tab grid light on memory.
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 360
        configuration.afterScreenUpdates = false
        Task {
            if let image = try? await webView.takeSnapshot(configuration: configuration) {
                snapshot = image
            }
        }
    }

    @objc private func pulledToRefresh(_ sender: UIRefreshControl) {
        if url == nil {
            sender.endRefreshing()
        } else {
            reload()
        }
    }

    private func endRefreshing() {
        webView.scrollView.refreshControl?.endRefreshing()
    }

    // MARK: JavaScript dialogs

    private var presenter: UIViewController? {
        var top = webView.window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: - Navigation

extension BrowserTab: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           !["http", "https", "about", "data", "blob", "file", "javascript"].contains(scheme) {
            // tel:, mailto:, maps:, App Store links, etc. go to the system.
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return (.cancel, preferences)
        }
        preferences.preferredContentMode = prefersDesktop ? .desktop : .recommended
        // Keep sites inside Atlas: don't hand YouTube (or any site with an app) to its app.
        // WebKit's "allow without trying app link" policy is allow + 2.
        let stayInAtlas = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
        return (stayInAtlas, preferences)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if !isAsleep { loadError = nil }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        applyZoom()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        endRefreshing()
        guard !isAsleep else { return }
        if !isPrivate, let url = webView.url {
            store?.recordVisit(url: url, title: webView.title ?? "")
        }
        store?.saveSession()
        updateSnapshot()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        endRefreshing()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        endRefreshing()
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        if nsError.domain == "WebKitErrorDomain" && (nsError.code == 102 || nsError.code == 204) { return }
        let failedURL = (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)
            ?? (nsError.userInfo[NSURLErrorFailingURLStringErrorKey] as? String).flatMap(URL.init(string:))
        loadError = LoadError(message: nsError.localizedDescription, url: failedURL)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - Pop-ups, new windows and dialogs

extension BrowserTab: WKUIDelegate {
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Links that open a new window (target="_blank") open in a new tab.
        guard let store else {
            webView.load(navigationAction.request)
            return nil
        }
        return store.openTabForPopup(configuration: configuration, opener: self).webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        store?.close(self)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        guard let presenter else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let alert = UIAlertController(title: frame.request.url?.displayHost, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume() })
            presenter.present(alert, animated: true)
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        guard let presenter else { return false }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let alert = UIAlertController(title: frame.request.url?.displayHost, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
            presenter.present(alert, animated: true)
        }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        guard let presenter else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let alert = UIAlertController(title: frame.request.url?.displayHost, message: prompt, preferredStyle: .alert)
            alert.addTextField { $0.text = defaultText }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: nil) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                continuation.resume(returning: alert?.textFields?.first?.text ?? "")
            })
            presenter.present(alert, animated: true)
        }
    }
}
