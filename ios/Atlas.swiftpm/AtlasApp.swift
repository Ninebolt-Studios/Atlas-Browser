import SwiftUI
import AVFoundation

@main
struct AtlasApp: App {
    @StateObject private var store = BrowserStore()
    @AppStorage("accent") private var accent = "orange"

    init() {
        // Plays like a media app: audio keeps going in the background and in picture-in-picture.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .tint(Color.accent(accent))
                .preferredColorScheme(.light)
                .onAppear(perform: MacWindow.configure)
                .onOpenURL { url in store.handle(url) }
        }
        .commands {
            BrowserCommands(store: store)
        }
    }
}

/// Hardware-keyboard shortcuts (iPad with a keyboard).
struct BrowserCommands: Commands {
    let store: BrowserStore

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Tab") { store.newTab() }
                .keyboardShortcut("t")
            Button("New Private Tab") { store.newTab(isPrivate: true) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Close Tab") { store.closeCurrentTab() }
                .keyboardShortcut("w")
            Button("Reopen Closed Tab") { store.reopenClosedTab() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Button("Open Location") { store.focusAddressToken += 1 }
                .keyboardShortcut("l")
        }
        CommandMenu("Page") {
            Button("Reload") { store.currentTab?.reload() }
                .keyboardShortcut("r")
            Button("Back") { store.currentTab?.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { store.currentTab?.goForward() }
                .keyboardShortcut("]")
            Button("Find on Page") { store.currentTab?.showFind() }
                .keyboardShortcut("f")
            Button("Reader") { store.currentTab?.openReader() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Hide Something on Page") { store.currentTab?.pickElementToHide() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
            Divider()
            Button("Zoom In") { zoom(by: 0.1) }
                .keyboardShortcut("+")
            Button("Zoom Out") { zoom(by: -0.1) }
                .keyboardShortcut("-")
            Button("Actual Size") { store.currentTab?.setZoom(1) }
                .keyboardShortcut("0")
        }
    }

    private func zoom(by step: CGFloat) {
        guard let tab = store.currentTab else { return }
        tab.setZoom(min(3, max(0.5, tab.zoom + step)))
    }
}

/// On the Mac: a sensible minimum window size and no separate title bar, so Atlas's own bar sits on top.
enum MacWindow {
    static func configure() {
        #if targetEnvironment(macCatalyst)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 560, height: 420)
            scene.titlebar?.titleVisibility = .hidden
            scene.titlebar?.toolbar = nil
        }
        #endif
    }
}
