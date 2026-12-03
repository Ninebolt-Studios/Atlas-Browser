import SwiftUI
import WebKit

/// Just the article: clean type, no ads, no scripts.
struct ReaderView: View {
    let article: ReaderArticle
    let onOpenLink: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("readerFontScale") private var fontScale = 1.0
    @AppStorage("readerTheme") private var themeKey = PageScripts.ReaderTheme.paper.rawValue
    @AppStorage("readerFont") private var fontKey = PageScripts.ReaderFont.serif.rawValue

    private var theme: PageScripts.ReaderTheme { PageScripts.ReaderTheme(rawValue: themeKey) ?? .paper }
    private var font: PageScripts.ReaderFont { PageScripts.ReaderFont(rawValue: fontKey) ?? .serif }

    var body: some View {
        NavigationStack {
            ReaderWebView(html: PageScripts.readerPage(article, fontScale: fontScale, theme: theme, font: font), baseURL: article.url) { url in
                dismiss()
                onOpenLink(url)
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(article.url.displayHost)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(theme.swatch, for: .navigationBar)
            .toolbarColorScheme(theme == .night ? .dark : .light, for: .navigationBar)
            .background(theme.swatch.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 2) {
                        Button {
                            fontScale = max(0.8, fontScale - 0.1)
                        } label: {
                            Image(systemName: "textformat.size.smaller")
                        }
                        .disabled(fontScale <= 0.8)
                        Button {
                            fontScale = min(1.6, fontScale + 0.1)
                        } label: {
                            Image(systemName: "textformat.size.larger")
                        }
                        .disabled(fontScale >= 1.6)
                        Menu {
                            Picker("Colors", selection: $themeKey) {
                                ForEach(PageScripts.ReaderTheme.allCases) { t in
                                    Label(t.name, systemImage: t == .night ? "moon.fill" : "circle.fill").tag(t.rawValue)
                                }
                            }
                            Picker("Font", selection: $fontKey) {
                                ForEach(PageScripts.ReaderFont.allCases) { f in Text(f.name).tag(f.rawValue) }
                            }
                        } label: {
                            Image(systemName: "paintpalette")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        ShareLink(item: article.url)
                        Button("Done") { dismiss() }.bold()
                    }
                }
            }
        }
    }
}

private struct ReaderWebView: UIViewRepresentable {
    let html: String
    let baseURL: URL
    let onLink: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onLink: onLink) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.isFindInteractionEnabled = true
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLink = onLink
        guard context.coordinator.loadedHTML != html else { return }
        context.coordinator.loadedHTML = html
        webView.loadHTMLString(html, baseURL: baseURL)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var onLink: (URL) -> Void
        var loadedHTML: String?

        init(onLink: @escaping (URL) -> Void) {
            self.onLink = onLink
        }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                // Links in-page (#footnotes) stay here; everything else opens in the tab.
                func page(_ u: URL?) -> Substring? { u?.absoluteString.split(separator: "#").first }
                if url.fragment != nil, page(url) == page(webView.url) {
                    return .allow
                }
                onLink(url)
                return .cancel
            }
            return .allow
        }
    }
}
