import SwiftUI

/// Bookmarks and searchable history.
struct LibraryView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss

    enum Kind: String, CaseIterable {
        case bookmarks = "Bookmarks"
        case history = "History"
    }

    @State private var section: Kind = .bookmarks
    @State private var query = ""

    private var filteredBookmarks: [Bookmark] {
        guard !query.isEmpty else { return store.bookmarks }
        return store.bookmarks.filter { matches($0.title, $0.url) }
    }

    private var filteredHistory: [HistoryItem] {
        guard !query.isEmpty else { return store.history }
        return store.history.filter { matches($0.title, $0.url) }
    }

    private func matches(_ title: String, _ url: URL) -> Bool {
        title.localizedCaseInsensitiveContains(query) || url.absoluteString.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        NavigationStack {
            List {
                switch section {
                case .bookmarks:
                    if filteredBookmarks.isEmpty {
                        ContentUnavailableView("No Bookmarks", systemImage: "star",
                                               description: Text("Use ⋯ → Add Bookmark on any page."))
                    }
                    ForEach(filteredBookmarks) { bookmark in
                        row(title: bookmark.title, url: bookmark.url, detail: bookmark.url.displayHost)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { filteredBookmarks[$0].id }
                        store.bookmarks.removeAll { ids.contains($0.id) }
                    }
                    .onMove { from, to in
                        guard query.isEmpty else { return }
                        store.bookmarks.move(fromOffsets: from, toOffset: to)
                    }
                case .history:
                    if filteredHistory.isEmpty {
                        ContentUnavailableView("No History", systemImage: "clock",
                                               description: Text("History stays on this device only."))
                    }
                    ForEach(filteredHistory) { item in
                        row(title: item.title, url: item.url,
                            detail: "\(item.url.displayHost) · \(item.date.formatted(.relative(presentation: .named)))")
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { filteredHistory[$0].id }
                        store.history.removeAll { ids.contains($0.id) }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search \(section.rawValue.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Library", selection: $section) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
                ToolbarItem(placement: .topBarLeading) {
                    if section == .bookmarks {
                        EditButton()
                    } else {
                        Button("Clear", role: .destructive) { store.clearHistory() }
                            .disabled(store.history.isEmpty)
                    }
                }
            }
        }
    }

    private func row(title: String, url: URL, detail: String) -> some View {
        Button {
            store.open(url)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                LetterIcon(title: title.isEmpty ? url.displayHost : title, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title.isEmpty ? url.displayHost : title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .contextMenu {
            Button { store.newTab(url: url); dismiss() } label: {
                Label("Open in New Tab", systemImage: "plus.square.on.square")
            }
            Button { store.newTab(isPrivate: true, url: url); dismiss() } label: {
                Label("Open in Private Tab", systemImage: "eyeglasses")
            }
            Button { UIPasteboard.general.url = url } label: {
                Label("Copy Link", systemImage: "doc.on.doc")
            }
        }
    }
}
