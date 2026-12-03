import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClearData = false
    @State private var message: String?
    @AppStorage("tabBar") private var showTabBar = true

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
                    WallpaperPicker()
                } header: {
                    Text("Wallpaper")
                } footer: {
                    Text("Shown behind your new-tab page.")
                }

                Section {
                    Toggle("Tab Bar", isOn: $showTabBar)
                    Toggle("Block Ads & Trackers", isOn: $store.blockAds)
                    Picker("Sleep Unused Tabs", selection: $store.sleepAfterMinutes) {
                        Text("After 10 Minutes").tag(10)
                        Text("After 30 Minutes").tag(30)
                        Text("After 2 Hours").tag(120)
                        Text("Never").tag(0)
                    }
                } header: {
                    Text("Speed")
                } footer: {
                    Text("Ads are stopped before they load. A sleeping tab gives back its memory and wakes, back where you left it, when you open it.")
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
                    LabeledContent("Version", value: "1.0")
                    LabeledContent("Engine", value: "WebKit")
                } footer: {
                    Text("Atlas · Ninebolt Studios")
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
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
