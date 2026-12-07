import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClearData = false
    @State private var message: String?
    @State private var importing = false
    @AppStorage("tabBar") private var showTabBar = true
    @AppStorage("haptics") private var haptics = true
    @ObservedObject private var lists = FilterLists.shared

    private var blockListStatus: String {
        if let error = lists.lastError, lists.ruleCount == 0 { return error }
        guard lists.ruleCount > 0, let at = lists.updatedAt else { return lists.isUpdating ? "Downloading…" : "Not downloaded yet" }
        return "\(lists.ruleCount.formatted()) rules · updated \(at.formatted(.relative(presentation: .named)))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Search Engine", selection: $store.engine) {
                        ForEach(SearchEngine.allCases) { engine in
                            Text(engine.name).tag(engine)
                        }
                    }
                } header: {
                    Text("Search")
                }

                Section {
                    ForEach(SiteShortcut.all) { shortcut in
                        HStack {
                            Text(shortcut.keyword)
                                .font(.body.monospaced().weight(.semibold))
                                .frame(minWidth: 44, alignment: .leading)
                            Text(shortcut.name)
                            Spacer()
                            Text("\(shortcut.keyword) cats")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Site Shortcuts")
                } footer: {
                    Text("Type a keyword, a space, then your search to search that site directly.")
                }

                AutoSaveSection()

                Section {
                    Button("Import Bookmarks…") { importing = true }
                } header: {
                    Text("Bookmarks")
                } footer: {
                    Text("In Safari, Chrome or Firefox, export your bookmarks as a file, then pick it here. They're added to your favorites.")
                }

                Section {
                    WallpaperPicker()
                } header: {
                    Text("Wallpaper")
                } footer: {
                    Text("Shown behind your new-tab page.")
                }

                Section {
                    AccentPicker()
                } header: {
                    Text("Color")
                } footer: {
                    Text("Used for buttons and highlights. Syncs with your save.")
                }

                Section {
                    Toggle("Dark Websites", isOn: $store.darkWebsites)
                    Toggle("Haptics", isOn: $haptics)
                } header: {
                    Text("Look & Feel")
                } footer: {
                    Text("Dark Websites turns light pages dark (photos and videos keep their colors). Sites that are already dark stay as they are.")
                }

                Section {
                    Toggle("Block Ads & Trackers", isOn: $store.blockAds)
                    if store.blockAds {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("EasyList + EasyPrivacy")
                                Text(blockListStatus).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if lists.isUpdating {
                                ProgressView()
                            } else {
                                Button("Update") { Task { await store.updateBlockLists() } }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                } header: {
                    Text("Ad Blocking")
                } footer: {
                    Text("The same lists uBlock Origin uses: tens of thousands of ad, tracker and annoyance rules. They update by themselves once a week.")
                }

                Section {
                    Toggle("Tab Bar", isOn: $showTabBar)
                    Picker("Sleep Unused Tabs", selection: $store.sleepAfterMinutes) {
                        Text("After 10 Minutes").tag(10)
                        Text("After 30 Minutes").tag(30)
                        Text("After 2 Hours").tag(120)
                        Text("Never").tag(0)
                    }
                } header: {
                    Text("Speed")
                } footer: {
                    Text("A sleeping tab gives back its memory and wakes, back where you left it, when you open it.")
                }

                Section {
                    Button("Show All Hidden Page Items") {
                        store.resetHiddenElements()
                        message = "Hidden items will show again."
                    }
                    .disabled(store.hiddenElements.isEmpty)
                    Button("Reset Page Zoom on All Sites") {
                        store.resetZoom()
                        message = "Page zoom reset."
                    }
                } header: {
                    Text("Sites")
                }

                Section {
                    Button("Clear History", role: .destructive) {
                        store.clearHistory()
                        message = "History cleared."
                    }
                    Button("Clear Cookies and Website Data", role: .destructive) {
                        confirmClearData = true
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("History, bookmarks and settings stay on this device unless you turn on Auto-save, which encrypts them first. Private tabs keep nothing once they're closed.")
                }

                Section {
                    LabeledContent("Version", value: "2.0")
                    LabeledContent("Engine", value: "WebKit")
                } footer: {
                    Text("Wick · Ninebolt Studios")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
            }
            .confirmationDialog("Sign out of all websites and clear their saved data?",
                                isPresented: $confirmClearData, titleVisibility: .visible) {
                Button("Clear Website Data", role: .destructive) {
                    Task {
                        await store.clearWebsiteData()
                        message = "Cookies and website data cleared."
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .plainText, .data]) { result in
                guard case .success(let url) = result else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url), let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    message = "That file couldn't be read."
                    return
                }
                let n = store.importBookmarks(html: html)
                message = n == 0 ? "No new bookmarks found in that file." : "Added \(n) bookmark\(n == 1 ? "" : "s") to your favorites."
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}


/// Round color swatches for the accent color.
struct AccentPicker: View {
    @AppStorage("accent") private var accent = "orange"
    var body: some View {
        HStack(spacing: 14) {
            ForEach(Color.accentKeys, id: \.self) { key in
                Button { accent = key; Haptics.select() } label: {
                    Circle().fill(Color.accent(key))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().stroke(Color.primary, lineWidth: accent == key ? 2.5 : 0).padding(-4))
                        .overlay(Circle().stroke(Color.black.opacity(0.1), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(key.capitalized)
            }
        }
        .padding(.vertical, 6)
    }
}
