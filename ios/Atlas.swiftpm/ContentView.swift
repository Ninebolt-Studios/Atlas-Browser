import SwiftUI
import WebKit

enum SheetKind: String, Identifiable {
    case tabs, library, settings, downloads
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var sheet: SheetKind?
    @AppStorage("setupDone") private var setupDone = false
    private let autoSaveTimer = Timer.publish(every: 90, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            if let tab = store.currentTab {
                BrowserScreen(tab: tab, sheet: $sheet)
            }
        }
        .sheet(item: $sheet) { kind in
            Group {
                switch kind {
                case .tabs: TabsView(startPrivate: store.currentTab?.isPrivate ?? false)
                case .library: LibraryView()
                case .settings: SettingsView()
                case .downloads: DownloadsView()
                }
            }
            .environmentObject(store)
            .tint(.atlas)
            .preferredColorScheme(.light)
        }
        .fullScreenCover(isPresented: Binding(get: { !setupDone }, set: { if !$0 { setupDone = true } })) {
            SetupView()
                .environmentObject(store)
                .tint(.atlas)
                .preferredColorScheme(.light)
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { store.saveSession() }
            // Auto-save: pick up changes from other devices when Atlas opens, send ours when it closes.
            if setupDone { Task { await SaveSync.shared.sync(store) } }
        }
        .onReceive(autoSaveTimer) { _ in
            if setupDone && scenePhase == .active { Task { await SaveSync.shared.sync(store) } }
        }
        .task {
            if setupDone { await SaveSync.shared.sync(store) }
        }
    }
}

// MARK: - Browser screen

struct BrowserScreen: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    @Binding var sheet: SheetKind?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @FocusState private var addressFocused: Bool
    @State private var addressText = ""
    @State private var keyboardUp = false
    @State private var swipe: CGFloat = 0
    @State private var downloadNote = false
    @AppStorage("tabBar") private var showTabBar = true
    @ObservedObject private var downloads = Downloads.shared

    /// While reading, the bars tuck away (iPhone) to give the page more room.
    private var collapsed: Bool { compact && tab.barsHidden && !addressFocused && tab.url != nil }

    /// iPhone (and iPad split view): bars at the bottom, within thumb reach.
    /// iPad full screen: one toolbar across the top.
    private var compact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        VStack(spacing: 0) {
            if !compact {
                topBar
                if showTabBar && !addressFocused {
                    tabStrip.padding(.bottom, 8).background(barBackground)
                }
                Divider()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // While typing into a web page, get the bar out of the way (as long as the address isn't being edited).
            if compact && (!keyboardUp || addressFocused) {
                if collapsed {
                    miniBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    Divider()
                    bottomBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: collapsed)
        .onChange(of: downloads.startedToken) {
            withAnimation { downloadNote = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .onAppear(perform: syncAddress)
        .onChange(of: tab.id) {
            addressFocused = false
            syncAddress()
        }
        .onChange(of: tab.url) {
            if !addressFocused { syncAddress() }
        }
        .onChange(of: addressFocused) {
            if addressFocused {
                addressText = store.engine.query(in: tab.url) ?? tab.url?.absoluteString ?? ""
                selectAllSoon()
            } else {
                syncAddress()
            }
        }
        .onChange(of: store.focusAddressToken) {
            addressFocused = true
        }
        .animation(.snappy, value: tab.isPickingElement)
        .animation(.snappy, value: tab.readerUnavailable)
        .sheet(item: $tab.readerArticle) { article in
            ReaderView(article: article) { url in store.open(url) }
                .tint(.atlas)
                .preferredColorScheme(.light)
        }
    }

    // MARK: Content

    private var content: some View {
        ZStack {
            WebContainer(webView: tab.webView)
                .opacity(tab.url == nil ? 0 : 1)
                .ignoresSafeArea(.container, edges: compact ? .top : [])

            if tab.url == nil {
                HomeView(isPrivate: tab.isPrivate) { addressFocused = true }
            }

            if let error = tab.loadError {
                ErrorPage(error: error) {
                    if let url = error.url { tab.load(url) } else { tab.reload() }
                }
            }

            if tab.isPickingElement {
                VStack {
                    HidePickerBanner(cancel: tab.cancelPicking)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if downloadNote {
                VStack {
                    Spacer()
                    Button { sheet = .downloads; downloadNote = false } label: {
                        Toast(text: "Downloading · tap to see", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 16)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation { downloadNote = false }
                }
            }

            if tab.readerUnavailable {
                VStack {
                    Spacer()
                    Toast(text: "No article found on this page", systemImage: "doc.plaintext")
                        .padding(.bottom, 16)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation { tab.readerUnavailable = false }
                }
            }

            if addressFocused && showSuggestions {
                SuggestionsView(text: addressText, current: tab, onPick: { url in
                    addressFocused = false
                    store.open(url)
                }, onSwitch: { other in
                    addressFocused = false
                    store.select(other)
                }, onSearch: go)
            }
        }
    }

    private var showSuggestions: Bool {
        let trimmed = addressText.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty
            && trimmed != tab.url?.absoluteString
            && trimmed != store.engine.query(in: tab.url)
    }

    // MARK: Bars

    private var topBar: some View {
        HStack(spacing: 14) {
            BarButton(systemImage: "chevron.backward", disabled: !tab.canGoBackOrClose, action: tab.goBack)
            BarButton(systemImage: "chevron.forward", disabled: !tab.canGoForward, action: tab.goForward)
            swipeableAddress
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            if addressFocused {
                Button("Cancel") { addressFocused = false }
            } else {
                shareButton
                BarButton(systemImage: "plus") { store.newTab(isPrivate: tab.isPrivate) }
                tabsButton
                menuButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(barBackground)
    }

    private var bottomBar: some View {
        VStack(spacing: 6) {
            if showTabBar && !addressFocused {
                tabStrip.padding(.horizontal, -12)
            }
            HStack(spacing: 10) {
                swipeableAddress
                if addressFocused {
                    Button("Cancel") { addressFocused = false }
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            if !addressFocused {
                HStack {
                    BarButton(systemImage: "chevron.backward", disabled: !tab.canGoBackOrClose, action: tab.goBack)
                    Spacer()
                    BarButton(systemImage: "chevron.forward", disabled: !tab.canGoForward, action: tab.goForward)
                    Spacer()
                    shareButton
                    Spacer()
                    tabsButton
                    Spacer()
                    menuButton
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(barBackground)
        .animation(.snappy(duration: 0.2), value: addressFocused)
    }

    /// A scrollable row of open tabs: tap to switch, x to close, + for a new tab.
    private var tabStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if !tab.isPrivate && !store.groups.isEmpty {
                        GroupMenu()
                    }
                    ForEach(store.visibleTabs(isPrivate: tab.isPrivate)) { t in
                        TabChip(tab: t, isCurrent: t.id == tab.id)
                            .id(t.id)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.8, anchor: .leading).combined(with: .opacity),
                                removal: .scale(scale: 0.5).combined(with: .opacity)))
                    }
                    Button { withAnimation(.snappy) { _ = store.newTab(isPrivate: tab.isPrivate) } } label: {
                        Image(systemName: "plus")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 36, height: 30)
                            .background(Color.white.opacity(0.7), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .animation(.smooth(duration: 0.25), value: store.tabs.count)
            }
            .onAppear { proxy.scrollTo(tab.id) }
            .onChange(of: tab.id) { withAnimation { proxy.scrollTo(tab.id) } }
        }
    }

    private var barBackground: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            if tab.isPrivate {
                Rectangle().fill(Color.purple.opacity(0.14))
            }
        }
        .ignoresSafeArea()
    }

    /// Swipe the address bar sideways to go to the next or previous tab.
    private var swipeableAddress: some View {
        addressField
            .offset(x: swipe)
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard !addressFocused, abs(value.translation.width) > abs(value.translation.height) else { return }
                        swipe = value.translation.width * 0.35
                    }
                    .onEnded { value in
                        guard !addressFocused else { return }
                        let dx = value.translation.width
                        if abs(dx) > 70 && abs(dx) > abs(value.translation.height) * 1.5 {
                            store.switchTab(by: dx < 0 ? 1 : -1)
                        }
                        withAnimation(.snappy(duration: 0.25)) { swipe = 0 }
                    }
            )
    }

    /// The small bar left while scrolling: just the site name. Tap it to bring everything back.
    private var miniBar: some View {
        Button {
            tab.barsHidden = false
        } label: {
            HStack(spacing: 5) {
                if tab.url?.scheme == "https" { Image(systemName: "lock.fill").font(.system(size: 9)) }
                Text(tab.url?.displayHost ?? "")
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .padding(.bottom, 2)
            .overlay(alignment: .bottom) {
                ProgressLine(progress: tab.progress)
                    .opacity(tab.isLoading ? 1 : 0)
                    .padding(.horizontal, 40)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(barBackground)
    }

    private var addressField: some View {
        HStack(spacing: 8) {
            Image(systemName: addressIcon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(tab.isPrivate ? "Private search or address" : "Search or enter address", text: $addressText)
                .focused($addressFocused)
                .keyboardType(.webSearch)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(go)
                .multilineTextAlignment(addressFocused || tab.url == nil ? .leading : .center)
            if addressFocused {
                if !addressText.isEmpty {
                    Button { addressText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            } else if tab.url != nil {
                Button(action: tab.reloadOrStop) {
                    Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) {
            ProgressLine(progress: tab.progress)
                .opacity(tab.isLoading ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: tab.isLoading)
                .padding(.horizontal, 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var addressIcon: String {
        if addressFocused || tab.url == nil { return "magnifyingglass" }
        if tab.isPrivate { return "eyeglasses" }
        return tab.url?.scheme == "https" ? "lock.fill" : "globe"
    }

    @ViewBuilder
    private var shareButton: some View {
        if let url = tab.url {
            ShareLink(item: url) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 19, weight: .regular))
                    .frame(width: 36, height: 36)
            }
        } else {
            BarButton(systemImage: "square.and.arrow.up", disabled: true) {}
        }
    }

    private var tabsButton: some View {
        Button {
            tab.updateSnapshot()
            sheet = .tabs
        } label: {
            TabCountIcon(count: store.visibleTabs(isPrivate: tab.isPrivate).count)
                .frame(width: 36, height: 36)
        }
        .contextMenu {
            Button { store.newTab() } label: { Label("New Tab", systemImage: "plus.square.on.square") }
            if !store.groups.isEmpty {
                Menu {
                    Button { store.switchGroup("") } label: { Text("Tabs") }
                    ForEach(store.groups, id: \.self) { g in
                        Button { store.switchGroup(g) } label: { Text(g) }
                    }
                } label: { Label("Switch Group", systemImage: "square.stack") }
            }
            Button { store.newTab(isPrivate: true) } label: { Label("New Private Tab", systemImage: "eyeglasses") }
            Divider()
            Button(role: .destructive) { store.close(tab) } label: { Label("Close This Tab", systemImage: "xmark") }
        }
    }

    private var menuButton: some View {
        Menu {
            BrowserMenuItems(tab: tab, sheet: $sheet)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 19, weight: .regular))
                .frame(width: 36, height: 36)
        }
        .menuOrder(.fixed)
    }

    // MARK: Helpers

    private func go() {
        let text = addressText
        addressFocused = false
        store.submit(text)
    }

    private func syncAddress() {
        if let query = store.engine.query(in: tab.url) {
            addressText = query
        } else {
            addressText = tab.url?.displayHost ?? ""
        }
    }

    /// Select the whole address when the bar is tapped, so typing replaces it.
    private func selectAllSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
        }
    }
}

// MARK: - Menu

struct BrowserMenuItems: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    @Binding var sheet: SheetKind?

    var body: some View {
        Group {
            if tab.url != nil {
                Button(action: tab.openReader) {
                    Label("Reader", systemImage: "doc.plaintext")
                }
                Button(action: tab.pickElementToHide) {
                    Label("Hide Something on Page", systemImage: "eye.slash")
                }
                if let url = tab.url, store.hiddenCount(on: url) > 0 {
                    Button {
                        store.showHiddenElements(on: url)
                    } label: {
                        Label("Show \(store.hiddenCount(on: url)) Hidden on This Site", systemImage: "eye")
                    }
                }
                Menu {
                    ForEach([0.75, 0.85, 1.0, 1.15, 1.3, 1.5, 1.75] as [CGFloat], id: \.self) { level in
                        Button {
                            tab.setZoom(level)
                        } label: {
                            if abs(tab.zoom - level) < 0.01 {
                                Label("\(Int(level * 100))%", systemImage: "checkmark")
                            } else {
                                Text("\(Int(level * 100))%")
                            }
                        }
                    }
                } label: {
                    Label("Page Zoom · \(Int(tab.zoom * 100))%", systemImage: "textformat.size")
                }
                Divider()
                Button {
                    store.toggleBookmark(for: tab)
                } label: {
                    store.isBookmarked(tab.url)
                        ? Label("Remove Bookmark", systemImage: "star.slash")
                        : Label("Add Bookmark", systemImage: "star")
                }
                Button { store.saveForLater(tab) } label: {
                    store.isInReadingList(tab.url)
                        ? Label("In Reading List", systemImage: "checkmark")
                        : Label("Save to Reading List", systemImage: "text.badge.plus")
                }
                .disabled(tab.isPrivate || store.isInReadingList(tab.url))
                Button(action: tab.showFind) {
                    Label("Find on Page", systemImage: "doc.text.magnifyingglass")
                }
                Button(action: tab.toggleDesktopSite) {
                    tab.prefersDesktop
                        ? Label("Request Mobile Site", systemImage: "iphone")
                        : Label("Request Desktop Site", systemImage: "desktopcomputer")
                }
                Toggle(isOn: $store.darkWebsites) {
                    Label("Dark Websites", systemImage: "moon")
                }
                Divider()
            }
            Button { store.newTab() } label: {
                Label("New Tab", systemImage: "plus.square.on.square")
            }
            Button { store.newTab(isPrivate: true) } label: {
                Label("New Private Tab", systemImage: "eyeglasses")
            }
            if !store.closedTabs.isEmpty {
                Button(action: store.reopenClosedTab) {
                    Label("Reopen Closed Tab", systemImage: "arrow.uturn.backward")
                }
            }
            Divider()
            Button { sheet = .library } label: {
                Label("Bookmarks, Reading List & History", systemImage: "book")
            }
            Button { sheet = .downloads } label: {
                Label(Downloads.shared.activeCount > 0 ? "Downloads (\(Downloads.shared.activeCount))" : "Downloads",
                      systemImage: "arrow.down.circle")
            }
            Button { sheet = .settings } label: {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }
}

// MARK: - Small pieces

struct BarButton: View {
    let systemImage: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .regular))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .disabled(disabled)
    }
}

struct TabCountIcon: View {
    let count: Int

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(lineWidth: 1.8)
                .frame(width: 21, height: 21)
            Text(count > 99 ? "∞" : "\(count)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
        }
    }
}

struct ProgressLine: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(Color.accentColor)
                .frame(width: max(8, proxy.size.width * progress), height: 2.5)
                .animation(.easeOut(duration: 0.2), value: progress)
        }
        .frame(height: 2.5)
    }
}

/// Hosts the current tab's WKWebView; swaps it out when the tab changes.
struct WebContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .systemBackground
        return view
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard webView.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
    }
}

struct ErrorPage: View {
    let error: LoadError
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Can't open this page")
                .font(.title3.bold())
            Text(error.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let host = error.url?.displayHost {
                Text(host).font(.footnote.monospaced()).foregroundStyle(.tertiary)
            }
            Button("Try Again", action: retry)
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}

struct HidePickerBanner: View {
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.tap.fill")
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                Text("Tap anything to hide it").font(.subheadline.weight(.semibold))
                Text("It stays hidden every time you visit this site.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Cancel", action: cancel)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .frame(maxWidth: 520)
    }
}

struct Toast: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}


/// One tab in the tab bar.
struct TabChip: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 6) {
            SiteIcon(url: tab.url, title: tab.displayTitle, size: 16)
            Text(tab.displayTitle)
                .font(.footnote.weight(isCurrent ? .semibold : .regular))
                .foregroundStyle(isCurrent ? .primary : .secondary)
                .lineLimit(1)
                .frame(maxWidth: 140, alignment: .leading)
            Button { Haptics.select(); withAnimation(.smooth(duration: 0.25)) { store.close(tab) } } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .frame(height: 30)
        .background(Color.white.opacity(0.7), in: Capsule())
        .overlay(Capsule().stroke(isCurrent ? Color.atlas : .clear, lineWidth: 1))
        .contentShape(Capsule())
        .onTapGesture {
            Haptics.select()
            withAnimation(.snappy) { store.select(tab) }
        }
    }
}

/// The group switcher at the start of the tab bar.
struct GroupMenu: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        Menu {
            Picker("Group", selection: Binding(get: { store.currentGroup }, set: { store.switchGroup($0) })) {
                Text("Tabs · \(store.tabCount(in: ""))").tag("")
                ForEach(store.groups, id: \.self) { g in
                    Text("\(g) · \(store.tabCount(in: g))").tag(g)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.stack").font(.caption2.weight(.semibold))
                Text(store.currentGroup.isEmpty ? "Tabs" : store.currentGroup)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.atlas)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color.atlas.opacity(0.12), in: Capsule())
        }
    }
}
