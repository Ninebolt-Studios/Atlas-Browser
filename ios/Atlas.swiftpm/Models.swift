import Foundation

enum SearchEngine: String, CaseIterable, Identifiable, Codable {
    case duckDuckGo, google, bing, brave, startpage, ecosia

    var id: String { rawValue }

    var name: String {
        switch self {
        case .duckDuckGo: return "DuckDuckGo"
        case .google: return "Google"
        case .bing: return "Bing"
        case .brave: return "Brave Search"
        case .startpage: return "Startpage"
        case .ecosia: return "Ecosia"
        }
    }

    private var base: String {
        switch self {
        case .duckDuckGo: return "https://duckduckgo.com/"
        case .google: return "https://www.google.com/search"
        case .bing: return "https://www.bing.com/search"
        case .brave: return "https://search.brave.com/search"
        case .startpage: return "https://www.startpage.com/do/search"
        case .ecosia: return "https://www.ecosia.org/search"
        }
    }

    private var queryName: String { self == .startpage ? "query" : "q" }

    func searchURL(for query: String) -> URL? {
        var components = URLComponents(string: base)
        components?.queryItems = [URLQueryItem(name: queryName, value: query)]
        return components?.url
    }

    /// If `url` is a results page from this engine, returns the search terms.
    func query(in url: URL?) -> String? {
        guard let url, let engineHost = URL(string: base)?.host(), url.host() == engineHost,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return nil }
        return items.first { $0.name == queryName }?.value
    }

    /// Turns whatever was typed in the address bar into a URL: a web address if it looks like one, otherwise a search.
    func url(from input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if !text.contains(" ") {
            if let url = URL(string: text), let scheme = url.scheme?.lowercased(),
               ["http", "https"].contains(scheme), url.host() != nil {
                return url
            }
            if text.lowercased().hasPrefix("about:") { return URL(string: text) }
            let looksLikeDomain = text.range(
                of: #"^[^\s/]+\.[a-z]{2,}(:\d+)?([/?#].*)?$"#,
                options: [.regularExpression, .caseInsensitive]
            ) != nil
            if looksLikeDomain || text.lowercased().hasPrefix("localhost") {
                return URL(string: "https://" + text)
            }
        }
        return searchURL(for: text)
    }
}

/// Type "yt lofi" to search YouTube directly, "w paris" for Wikipedia, and so on.
struct SiteShortcut: Identifiable {
    let keyword: String
    let name: String
    let template: String

    var id: String { keyword }

    static let all: [SiteShortcut] = [
        SiteShortcut(keyword: "w", name: "Wikipedia", template: "https://en.wikipedia.org/w/index.php?search=%s"),
        SiteShortcut(keyword: "yt", name: "YouTube", template: "https://www.youtube.com/results?search_query=%s"),
        SiteShortcut(keyword: "gh", name: "GitHub", template: "https://github.com/search?q=%s"),
        SiteShortcut(keyword: "r", name: "Reddit", template: "https://www.reddit.com/search/?q=%s"),
        SiteShortcut(keyword: "a", name: "Amazon", template: "https://www.amazon.com/s?k=%s"),
        SiteShortcut(keyword: "m", name: "Maps", template: "https://maps.apple.com/?q=%s"),
        SiteShortcut(keyword: "img", name: "Image Search", template: "https://duckduckgo.com/?ia=images&iax=images&q=%s"),
        SiteShortcut(keyword: "g", name: "Google", template: "https://www.google.com/search?q=%s")
    ]

    /// Splits "yt lofi beats" into (YouTube shortcut, "lofi beats").
    static func match(_ input: String) -> (SiteShortcut, String)? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let space = text.firstIndex(of: " ") else { return nil }
        let keyword = text[..<space].lowercased()
        let query = text[space...].trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, let shortcut = all.first(where: { $0.keyword == keyword }) else { return nil }
        return (shortcut, query)
    }

    func url(for query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=#?/")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }
}

struct ReaderArticle: Identifiable {
    let id = UUID()
    let title: String
    let byline: String
    let html: String
    let url: URL
}

struct Bookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL

    static let defaults: [Bookmark] = [
        Bookmark(title: "Wikipedia", url: URL(string: "https://en.m.wikipedia.org")!),
        Bookmark(title: "YouTube", url: URL(string: "https://m.youtube.com")!),
        Bookmark(title: "GitHub", url: URL(string: "https://github.com")!),
        Bookmark(title: "Ninebolt", url: URL(string: "https://ninebolt-studios.github.io/Ninebolt-Studios-Website/")!)
    ]
}

/// A page saved for later. Synced as {url, title, t, read?}.
struct ReadingItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL
    var added = Date()
    var read = false
}

struct HistoryItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: URL
    var date = Date()
}

struct SavedTab: Codable {
    var url: URL
    var title: String
    var group: String? = nil
}

struct SavedSession: Codable {
    var tabs: [SavedTab]
    var selectedIndex: Int?
    var group: String? = nil
}

struct LoadError: Equatable {
    var message: String
    var url: URL?
}

extension URL {
    /// Short host for display, without "www." / "m.".
    var displayHost: String {
        var host = self.host() ?? absoluteString
        for prefix in ["www.", "m."] where host.hasPrefix(prefix) {
            host.removeFirst(prefix.count)
        }
        return host
    }
}
