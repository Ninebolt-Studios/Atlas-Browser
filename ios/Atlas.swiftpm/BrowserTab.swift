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
    /// Which tab group (space) this tab is in; "" is the main one.
    @Published var group = ""
    /// The bars tuck away while you scroll down a page, and come back when you scroll up.
    @Published var barsHidden = false

    private var scrollObserver: NSKeyValueObservation?
    private var lastOffset: CGFloat = 0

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
         restoredTitle: String = "",
         group: String = "") {
        self.isPrivate = isPrivate
        self.group = isPrivate ? "" : group
        self.store = store
        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isFindInteractionEnabled = true
        webView.backgroundColor = .systemBackground

        // Pull to refresh is iPhone/iPad only: macOS refuses UIRefreshControl and closes the app.
        #if !targetEnvironment(macCatalyst)
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
        #endif

        scrollObserver = webView.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated { self?.scrolled(scrollView) }
        }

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

    // MARK: Hiding the bars while scrolling

    private func scrolled(_ scrollView: UIScrollView) {
        let y = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        defer { lastOffset = y }
        guard scrollView.isTracking || scrollView.isDecelerating else { return }
        if y < 40 {
            if barsHidden { barsHidden = false }
            return
        }
        let delta = y - lastOffset
        if delta > 6, !barsHidden, scrollView.contentSize.height > scrollView.bounds.height * 1.4 {
            barsHidden = true
        } else if delta < -10, barsHidden {
            barsHidden = false
        }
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
        Haptics.tap()
        if canGoBack {
            webView.goBack()
        } else if opener != nil {
            store?.close(self)
        }
    }

    func goForward() {
        Haptics.tap()
        webView.goForward()
    }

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
            Haptics.tap(.medium)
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
        if navigationAction.shouldPerformDownload {
            return (.download, preferences)
        }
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

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            return .download
        }
        return navigationResponse.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        Downloads.shared.track(download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        Downloads.shared.track(download)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if !isAsleep { loadError = nil }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        applyZoom()
        barsHidden = false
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

    /// Press and hold a link: a live preview, plus ways to open it.
    func webView(_ webView: WKWebView,
                 contextMenuConfigurationFor elementInfo: WKContextMenuElementInfo) async -> UIContextMenuConfiguration? {
        guard let url = elementInfo.linkURL, url.scheme?.hasPrefix("http") == true else { return nil }
        let isPrivate = self.isPrivate
        return UIContextMenuConfiguration(identifier: nil, previewProvider: {
            LinkPreviewController(url: url, isPrivate: isPrivate)
        }, actionProvider: { [weak self] _ in
            UIMenu(children: [
                UIAction(title: "Open in New Tab", image: UIImage(systemName: "plus.square.on.square")) { _ in
                    MainActor.assumeIsolated { self?.store?.openInBackground(url, from: self) }
                },
                UIAction(title: "Open in Private Tab", image: UIImage(systemName: "eyeglasses")) { _ in
                    MainActor.assumeIsolated { _ = self?.store?.newTab(isPrivate: true, url: url) }
                },
                UIAction(title: "Copy Link", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.url = url
                },
                UIAction(title: "Download Linked File", image: UIImage(systemName: "arrow.down.circle")) { _ in
                    MainActor.assumeIsolated {
                        self?.webView.startDownload(using: URLRequest(url: url)) { Downloads.shared.track($0) }
                    }
                }
            ])
        })
    }

    func webView(_ webView: WKWebView,
                 contextMenuForElement elementInfo: WKContextMenuElementInfo,
                 willCommitWithAnimator animator: UIContextMenuInteractionCommitAnimating) {
        guard let url = elementInfo.linkURL else { return }
        animator.addCompletion { [weak self] in
            MainActor.assumeIsolated { self?.load(url) }
        }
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

/// The live page shown when you press and hold a link.
final class LinkPreviewController: UIViewController {
    private let url: URL
    private let isPrivate: Bool

    init(url: URL, isPrivate: Bool) {
        self.url = url
        self.isPrivate = isPrivate
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = CGSize(width: 390, height: 600)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = isPrivate ? .nonPersistent() : .default()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: url))
        view = webView
    }
}

/// Little taps you feel when something happens (can be turned off in Settings).
enum Haptics {
    static var on: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }

    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard on else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func select() {
        guard on else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        guard on else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
