import SwiftUI

/// The new-tab page: your open tabs and favorites, on black. Nothing else.
struct HomeView: View {
    @EnvironmentObject private var store: BrowserStore
    let isPrivate: Bool
    let onSearchTap: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 64, maximum: 84), spacing: 10)]

    private var openTabs: [BrowserTab] {
        Array(store.tabs.filter { $0.isPrivate == isPrivate && $0.url != nil }.prefix(5))
    }

    @AppStorage("wallpaper") private var wallpaper = Wallpaper.aurora.rawValue
    /// Graphite and photo wallpapers are dark, so text on them turns white.
    private var darkWallpaper: Bool { wallpaper == Wallpaper.black.rawValue || wallpaper == Wallpaper.photo.rawValue }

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
    /// Atlas's one accent colour: the blue dot from the icon.
    static let atlas = Color(red: 0.18, green: 0.42, blue: 1.0)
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

/// Live matches from bookmarks and history while typing in the address bar.
struct SuggestionsView: View {
    @EnvironmentObject private var store: BrowserStore
    let text: String
    let onPick: (URL) -> Void
    let onSearch: () -> Void

    private struct Suggestion: Identifiable {
        var id: String { url.absoluteString }
        let title: String
        let url: URL
        let isBookmark: Bool
    }

    private var matches: [Suggestion] {
        let query = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return [] }
        var seen = Set<String>()
        var result: [Suggestion] = []
        let candidates = store.bookmarks.map { Suggestion(title: $0.title, url: $0.url, isBookmark: true) }
            + store.history.map { Suggestion(title: $0.title, url: $0.url, isBookmark: false) }
        for item in candidates where result.count < 6 {
            guard item.title.lowercased().contains(query) || item.url.absoluteString.lowercased().contains(query),
                  seen.insert(item.id).inserted else { continue }
            result.append(item)
        }
        return result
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
            if !matches.isEmpty {
                Section {
                    ForEach(matches) { item in
                        Button { onPick(item.url) } label: {
                            HStack(spacing: 12) {
                                LetterIcon(title: item.title.isEmpty ? item.url.displayHost : item.title, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title.isEmpty ? item.url.displayHost : item.title).lineLimit(1)
                                    Text(item.url.displayHost).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if item.isBookmark {
                                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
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
