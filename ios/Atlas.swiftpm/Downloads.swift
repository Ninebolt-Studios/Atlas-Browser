import SwiftUI
import WebKit
import QuickLook

/// Files downloaded from websites. They go to Atlas's Downloads folder, which shows up in the Files app
/// under On My iPhone/iPad → Atlas.
@MainActor
final class Downloads: NSObject, ObservableObject {
    static let shared = Downloads()

    final class Item: ObservableObject, Identifiable {
        let id = UUID()
        @Published var name: String
        @Published var progress: Double = 0
        @Published var file: URL?
        @Published var failed = false
        @Published var bytes: Int64 = 0
        weak var download: WKDownload?
        var observer: NSKeyValueObservation?
        let date = Date()
        init(name: String) { self.name = name }
        var isDone: Bool { file != nil }
    }

    @Published private(set) var items: [Item] = []
    /// Bumped when a download starts, so the browser can show a little "Downloading" note.
    @Published var startedToken = 0
    /// Where each running download is being written (kept until it finishes).
    private var pending: [ObjectIdentifier: URL] = [:]

    static var folder: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
        super.init()
        // Files from earlier sessions.
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: keys)) ?? []
        items = files
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) >
                      ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .map { url in
                let item = Item(name: url.lastPathComponent)
                item.file = url
                item.progress = 1
                item.bytes = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                return item
            }
    }

    var activeCount: Int { items.filter { !$0.isDone && !$0.failed }.count }

    func track(_ download: WKDownload) {
        download.delegate = self
        let item = Item(name: download.originalRequest?.url?.lastPathComponent ?? "Download")
        item.download = download
        item.observer = download.progress.observe(\.fractionCompleted) { progress, _ in
            let value = progress.fractionCompleted
            let bytes = progress.completedUnitCount
            Task { @MainActor in
                item.progress = value
                item.bytes = bytes
            }
        }
        items.insert(item, at: 0)
        startedToken += 1
        Haptics.tap()
    }

    func cancel(_ item: Item) {
        item.download?.cancel()
        item.failed = true
    }

    func remove(_ item: Item) {
        item.download?.cancel()
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        items.removeAll { $0.id == item.id }
    }

    func clearAll() {
        for item in items { remove(item) }
    }

    private func item(for download: WKDownload) -> Item? { items.first { $0.download === download } }

    /// Opens the Files app right at the file.
    static func showInFiles(_ file: URL) {
        let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
        if let url = URL(string: "shareddocuments://" + path) {
            UIApplication.shared.open(url)
        }
    }
}

extension Downloads: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let safe = suggestedFilename.replacingOccurrences(of: "/", with: "-")
        var dest = Self.folder.appendingPathComponent(safe.isEmpty ? "Download" : safe)
        // Don't overwrite: "file.pdf" → "file 2.pdf".
        let base = dest.deletingPathExtension().lastPathComponent
        let ext = dest.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = Self.folder.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        if let item = item(for: download) { item.name = dest.lastPathComponent }
        pending[ObjectIdentifier(download)] = dest
        return dest
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let item = item(for: download) else { return }
        item.file = pending.removeValue(forKey: ObjectIdentifier(download))
        item.progress = 1
        item.observer = nil
        Haptics.success()
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard let item = item(for: download) else { return }
        item.failed = true
        item.observer = nil
        pending.removeValue(forKey: ObjectIdentifier(download))
    }
}


// MARK: - Downloads screen

struct DownloadsView: View {
    @ObservedObject private var downloads = Downloads.shared
    @Environment(\.dismiss) private var dismiss
    @State private var preview: URL?

    var body: some View {
        NavigationStack {
            List {
                if downloads.items.isEmpty {
                    ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle",
                                           description: Text("Files you download from websites show up here and in the Files app."))
                }
                ForEach(downloads.items) { item in
                    DownloadRow(item: item, preview: $preview)
                }
                .onDelete { offsets in
                    offsets.map { downloads.items[$0] }.forEach(downloads.remove)
                }
            }
            .navigationTitle("Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.bold() }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Open Files") { Downloads.showInFiles(Downloads.folder) }
                }
            }
            .quickLookPreview($preview)
        }
    }
}

private struct DownloadRow: View {
    @ObservedObject var item: Downloads.Item
    @Binding var preview: URL?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(item.failed ? Color.red : Color.atlas)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).lineLimit(1)
                if item.isDone {
                    Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file) + " · " +
                         item.date.formatted(.relative(presentation: .named)))
                        .font(.caption).foregroundStyle(.secondary)
                } else if item.failed {
                    Text("Stopped").font(.caption).foregroundStyle(.secondary)
                } else {
                    ProgressView(value: item.progress).tint(.atlas)
                    Text(ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let file = item.file {
                Button { Downloads.showInFiles(file) } label: {
                    Image(systemName: "folder").font(.body.weight(.medium))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Open in Files")
            } else if !item.failed {
                Button { Downloads.shared.cancel(item) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if let file = item.file { preview = file } }
        .contextMenu {
            if let file = item.file {
                Button { preview = file } label: { Label("Open", systemImage: "eye") }
                Button { Downloads.showInFiles(file) } label: { Label("Open in Files", systemImage: "folder") }
                ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }
            }
            Button(role: .destructive) { Downloads.shared.remove(item) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    private var icon: String {
        if item.failed { return "exclamationmark.circle" }
        if !item.isDone { return "arrow.down.circle" }
        switch (item.name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext"
        case "jpg", "jpeg", "png", "gif", "heic", "webp": return "photo"
        case "mp4", "mov", "m4v", "webm": return "film"
        case "mp3", "m4a", "wav", "aac": return "music.note"
        case "zip", "rar", "7z", "gz": return "doc.zipper"
        default: return "doc"
        }
    }
}
