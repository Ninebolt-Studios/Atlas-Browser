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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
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
        .background(Color.black.ignoresSafeArea())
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
                .fill(Color(white: 0.11))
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
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

extension Color {
    /// Atlas's one accent colour: the blue dot from the icon.
    static let atlas = Color(red: 0.30, green: 0.49, blue: 1.0)
}

struct AtlasMark: View {
    var size: CGFloat = 64
    var isPrivate = false

    var body: some View {
        Image(systemName: isPrivate ? "eyeglasses" : "moon.stars.fill")
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(isPrivate ? Color(red: 0.56, green: 0.69, blue: 1) : Color.atlas)
            .frame(width: size, height: size)
            .background(Color.black, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
            )
    }
}
