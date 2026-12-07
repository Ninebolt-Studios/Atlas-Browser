import SwiftUI

/// The new-tab page: your open tabs and favorites, on black. Nothing else.
struct HomeView: View {
    @EnvironmentObject private var store: BrowserStore
    let isPrivate: Bool
    let onSearchTap: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 64, maximum: 84), spacing: 10)]

    private var openTabs: [BrowserTab] {
        Array(store.visibleTabs(isPrivate: isPrivate).filter { $0.url != nil }.prefix(5))
    }

    @AppStorage("wallpaper") private var wallpaper = Wallpaper.wick.rawValue
    /// Graphite and photo wallpapers are dark, so text on them turns white.
    private var darkWallpaper: Bool { (Wallpaper(rawValue: wallpaper) ?? .wick).isDark }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 4) {
                        Text(context.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                            .font(.system(size: 76, weight: .light, design: .rounded))
                            .monospacedDigit()
                        Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .padding(.bottom, 14)
                }
                if isPrivate {
                    Text("Private")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.atlas)
                    Text("Nothing from private tabs is kept once you close them.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }

                if !openTabs.isEmpty {
                    SectionHeader(title: "Tabs")
                    ForEach(openTabs) { tab in
                        HomeTabRow(tab: tab)
                    }
                }

                if !store.bookmarks.isEmpty {
                    SectionHeader(title: "Favorites")
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                        ForEach(store.bookmarks) { bookmark in
                            Button { store.open(bookmark.url) } label: {
                                FavoriteTile(bookmark: bookmark)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button { store.newTab(isPrivate: isPrivate, url: bookmark.url) } label: {
                                    Label("Open in New Tab", systemImage: "plus.square.on.square")
                                }
                                Button(role: .destructive) {
                                    store.bookmarks.removeAll { $0.id == bookmark.id }
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.top, 6)
                }

                if !isPrivate {
                    let most = store.mostVisited()
                    if !most.isEmpty {
                        SectionHeader(title: "Most Visited")
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                            ForEach(most, id: \.self) { url in
                                Button { store.open(url) } label: {
                                    FavoriteTile(bookmark: Bookmark(title: url.displayHost, url: url))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 6)
                    }

                    let unread = store.readingList.filter { !$0.read }.prefix(3)
                    if !unread.isEmpty {
                        SectionHeader(title: "Reading List")
                        ForEach(Array(unread)) { item in
                            Button { store.openReading(item) } label: {
                                HStack(spacing: 12) {
                                    LetterIcon(title: item.title, size: 28)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title).lineLimit(1)
                                        Text(item.url.displayHost).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { store.readingList.removeAll { $0.id == item.id } } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(WallpaperBackground(isPrivate: isPrivate))
        .environment(\.colorScheme, darkWallpaper && !isPrivate ? .dark : .light)
    }
}

private struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 26)
            .padding(.bottom, 4)
    }
}

private struct HomeTabRow: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: 12) {
            Button { store.select(tab) } label: {
                HStack(spacing: 12) {
                    SiteIcon(url: tab.url, title: tab.displayTitle, size: 22)
                    Text(tab.displayTitle)
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { store.close(tab) } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
        }
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct FavoriteTile: View {
    let bookmark: Bookmark

    var body: some View {
        VStack(spacing: 6) {
            SiteIcon(url: bookmark.url, title: bookmark.title, size: 52)
            Text(bookmark.title)
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The site's own icon (fetched once, then cached by iOS), or its first letter.
struct SiteIcon: View {
    let url: URL?
    let title: String
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.white.opacity(0.7))
            if let host = url?.host(), let iconURL = URL(string: "https://icons.duckduckgo.com/ip3/\(host).ico") {
                AsyncImage(url: iconURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().padding(size * 0.2)
                    } else {
                        letter
                    }
                }
            } else {
                letter
            }
        }
        .frame(width: size, height: size)
    }

    private var letter: some View {
        Text(String(title.first ?? "•").uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

/// A plain grey tile with the site's first letter.
struct LetterIcon: View {
    let title: String
    var size: CGFloat = 40

    var body: some View {
        Text(String(title.first ?? "•").uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

extension Color {
    /// The accent colour picked in Settings (orange, the flame, by default). Same keys and colours as the other apps.
    static var atlas: Color { accent(UserDefaults.standard.string(forKey: "accent") ?? "orange") }
    static let accentKeys = ["orange", "blue", "purple", "green", "pink", "white"]
    static func accent(_ key: String) -> Color {
        switch key {
        case "blue": return Color(hex: 0x2F6BFF)
        case "purple": return Color(hex: 0x8B6CF6)
        case "green": return Color(hex: 0x23A64A)
        case "pink": return Color(hex: 0xF0365A)
        case "white": return Color(hex: 0x1D1F23)
        default: return Color(hex: 0xF08C00)
        }
    }
}

struct AtlasMark: View {
    var size: CGFloat = 64
    var isPrivate = false

    var body: some View {
        Image(systemName: isPrivate ? "eyeglasses" : "moon.stars.fill")
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(isPrivate ? Color(red: 0.56, green: 0.69, blue: 1) : Color.atlas)
            .frame(width: size, height: size)
            .background(Color.white, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
    }
}

/// Live matches while typing in the address bar: open tabs to jump to, then favorites and history.
struct SuggestionsView: View {
    @EnvironmentObject private var store: BrowserStore
    let text: String
    let current: BrowserTab
    let onPick: (URL) -> Void
    let onSwitch: (BrowserTab) -> Void
    let onSearch: () -> Void

    private struct Suggestion: Identifiable {
        var id: String { url.absoluteString }
        let title: String
        let url: URL
        let isBookmark: Bool
        let visits: Int
    }

    private var query: String { text.trimmingCharacters(in: .whitespaces).lowercased() }

    private func hit(_ title: String, _ url: URL) -> Bool {
        title.lowercased().contains(query) || url.absoluteString.lowercased().contains(query)
    }

    private var openTabs: [BrowserTab] {
        guard !query.isEmpty else { return [] }
        return Array(store.tabs.filter { $0.id != current.id && $0.isPrivate == current.isPrivate && $0.url != nil
            && hit($0.displayTitle, $0.url!) }.prefix(3))
    }

    private var matches: [Suggestion] {
        guard !query.isEmpty else { return [] }
        let openURLs = Set(openTabs.compactMap { $0.url?.absoluteString })
        // Count visits so the places you go most rise to the top.
        var visits: [String: Int] = [:]
        for item in store.history.prefix(600) { visits[item.url.absoluteString, default: 0] += 1 }
        var seen = openURLs
        var result: [Suggestion] = []
        for b in store.bookmarks where hit(b.title, b.url) && seen.insert(b.url.absoluteString).inserted {
            result.append(Suggestion(title: b.title, url: b.url, isBookmark: true, visits: visits[b.url.absoluteString] ?? 0))
        }
        var fromHistory: [Suggestion] = []
        for h in store.history.prefix(1000) where hit(h.title, h.url) && seen.insert(h.url.absoluteString).inserted {
            fromHistory.append(Suggestion(title: h.title, url: h.url, isBookmark: false, visits: visits[h.url.absoluteString] ?? 1))
        }
        // Sites whose address starts with what you typed come first ("you" → youtube.com).
        fromHistory.sort { a, b in
            let pa = a.url.displayHost.lowercased().hasPrefix(query), pb = b.url.displayHost.lowercased().hasPrefix(query)
            if pa != pb { return pa }
            return a.visits > b.visits
        }
        return Array((result + fromHistory).prefix(7))
    }

    var body: some View {
        List {
            Button(action: onSearch) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(text).lineLimit(1)
                        Text(store.shortcutDescription(for: text) ?? "Search \(store.engine.name)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !openTabs.isEmpty {
                Section("Switch to Tab") {
                    ForEach(openTabs) { t in
                        Button { onSwitch(t) } label: {
                            HStack(spacing: 12) {
                                SiteIcon(url: t.url, title: t.displayTitle, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.displayTitle).lineLimit(1)
                                    Text(t.group.isEmpty ? (t.url?.displayHost ?? "") : "\(t.url?.displayHost ?? "") · \(t.group)")
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "arrow.right.square").foregroundStyle(Color.atlas)
                            }
                        }
                    }
                }
            }
            if !matches.isEmpty {
                Section(openTabs.isEmpty ? "" : "Favorites & History") {
                    ForEach(matches) { item in
                        Button { onPick(item.url) } label: {
                            HStack(spacing: 12) {
                                SiteIcon(url: item.url, title: item.title.isEmpty ? item.url.displayHost : item.title, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title.isEmpty ? item.url.displayHost : item.title).lineLimit(1)
                                    Text(item.url.displayHost).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if item.isBookmark {
                                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                                } else if item.visits > 2 {
                                    Image(systemName: "clock.arrow.circlepath").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.immediately)
        .foregroundStyle(.primary)
    }
}
