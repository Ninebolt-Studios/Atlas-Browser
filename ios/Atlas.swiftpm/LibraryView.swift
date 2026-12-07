import SwiftUI

/// Bookmarks and searchable history.
struct LibraryView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss

    enum Kind: String, CaseIterable {
        case bookmarks = "Bookmarks"
        case reading = "Reading"
        case history = "History"
    }

    @State private var section: Kind = .bookmarks
    @State private var query = ""

    private var filteredBookmarks: [Bookmark] {
        guard !query.isEmpty else { return store.bookmarks }
        return store.bookmarks.filter { matches($0.title, $0.url) }
    }

    private var filteredReading: [ReadingItem] {
        guard !query.isEmpty else { return store.readingList }
        return store.readingList.filter { matches($0.title, $0.url) }
    }

    /// History search also understands days: "tuesday", "yesterday", "last week", "nov 28".
    private var filteredHistory: [HistoryItem] {
        guard !query.isEmpty else { return store.history }
        let q = query.lowercased()
        return store.history.filter { matches($0.title, $0.url) || q.count >= 3 && Self.dayWords($0.date).contains { $0.contains(q) || q.contains($0) && $0.count > 3 } }
    }

    /// Words that describe the day something was visited.
    private static func dayWords(_ date: Date) -> [String] {
        let cal = Calendar.current
        var words = [dayTitle(date).lowercased(),
                     date.formatted(.dateTime.weekday(.wide)).lowercased(),
                     date.formatted(.dateTime.month(.abbreviated).day()).lowercased(),
                     date.formatted(.dateTime.month(.wide).day()).lowercased()]
        if let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: .now)).day {
            if days < 7 { words.append("this week") }
            if days >= 7 && days < 14 { words.append("last week") }
        }
        return words
    }

    private static func dayTitle(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: .now)).day, days < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// History split into days, newest first.
    private var historyByDay: [(title: String, items: [HistoryItem])] {
        var result: [(title: String, items: [HistoryItem])] = []
        for item in filteredHistory {
            let title = Self.dayTitle(item.date)
            if result.last?.title == title {
                result[result.count - 1].items.append(item)
            } else {
                result.append((title, [item]))
            }
        }
        return result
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
                case .reading:
                    if filteredReading.isEmpty {
                        ContentUnavailableView("Nothing Saved", systemImage: "text.badge.plus",
                                               description: Text("Use ⋯ → Save to Reading List on any page to read it later."))
                    }
                    ForEach(filteredReading) { item in
                        Button {
                            store.openReading(item)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                LetterIcon(title: item.title, size: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).foregroundStyle(item.read ? .secondary : .primary).fontWeight(item.read ? .regular : .semibold).lineLimit(1)
                                    Text(item.url.displayHost + (item.read ? " · read" : ""))
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { filteredReading[$0].id }
                        store.readingList.removeAll { ids.contains($0.id) }
                    }
                case .history:
                    if filteredHistory.isEmpty {
                        ContentUnavailableView("No History", systemImage: "clock",
                                               description: Text("History stays on this device only."))
                    }
                    ForEach(historyByDay, id: \.title) { day in
                        Section(day.title) {
                            ForEach(day.items) { item in
                                row(title: item.title, url: item.url,
                                    detail: "\(item.url.displayHost) · \(item.date.formatted(date: .omitted, time: .shortened))")
                            }
                            .onDelete { offsets in
                                let ids = offsets.map { day.items[$0].id }
                                store.history.removeAll { ids.contains($0.id) }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: section == .history ? "Search history, or a day like \"tuesday\"" : section == .reading ? "Search reading list" : "Search bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Library", selection: $section) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 300)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
                ToolbarItem(placement: .topBarLeading) {
                    if section == .bookmarks {
                        EditButton()
                    } else if section == .history {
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
