import SwiftUI
import WebKit
import Combine

/// App-wide state: tabs, bookmarks, history and settings.
@MainActor
final class BrowserStore: ObservableObject {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published var currentTabID: UUID? {
        didSet {
            if oldValue != currentTabID, let old = tabs.first(where: { $0.id == oldValue }) {
                old.lastViewed = .now
            }
        }
    }
    @Published var bookmarks: [Bookmark] = [] {
        didSet { persist(bookmarks, key: Keys.bookmarks) }
    }
    @Published var readingList: [ReadingItem] = [] {
        didSet { persist(readingList, key: Keys.reading) }
    }
    @Published var history: [HistoryItem] = [] {
        didSet { scheduleHistorySave() }
    }
    @Published var engine: SearchEngine {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: Keys.engine) }
    }
    @Published var blockAds: Bool {
        didSet {
            UserDefaults.standard.set(blockAds, forKey: Keys.blockAds)
            applyContentRules()
            currentTab?.reload()
        }
    }
    /// 0 means never.
    @Published var sleepAfterMinutes: Int {
        didSet { UserDefaults.standard.set(sleepAfterMinutes, forKey: Keys.sleepAfter) }
    }
    /// Site host → CSS selectors the person tapped away.
    @Published private(set) var hiddenElements: [String: [String]] {
        didSet {
            persist(hiddenElements, key: Keys.hidden)
            applyUserScripts()
        }
    }
    /// Dark mode for websites that don't have their own.
    @Published var darkWebsites: Bool {
        didSet {
            UserDefaults.standard.set(darkWebsites, forKey: Keys.darkWebsites)
            applyUserScripts()
            tabs.filter { $0.url != nil && !$0.isAsleep }.forEach { $0.reload() }
        }
    }
    /// Tab groups (spaces) besides the main one, in order.
    @Published var groups: [String] {
        didSet { UserDefaults.standard.set(groups, forKey: Keys.groups) }
    }
    /// The group being shown; "" is the main one.
    @Published private(set) var currentGroup: String
    @Published private(set) var closedTabs: [SavedTab] = []
    /// Bumped to ask the address bar to take keyboard focus (⌘L).
    @Published var focusAddressToken = 0

    private var zoomLevels: [String: Double]
    private var ruleList: WKContentRuleList?
    private var easyList: WKContentRuleList?
    private var privateDataStore: WKWebsiteDataStore
    private var cancellables = Set<AnyCancellable>()
    private var historySaveTask: Task<Void, Never>?

    private enum Keys {
        static let bookmarks = "bookmarks"
        static let history = "history"
        static let engine = "searchEngine"
        static let blockAds = "blockAds"
        static let sleepAfter = "sleepAfterMinutes"
        static let hidden = "hiddenElements"
        static let zoom = "zoomLevels"
        static let session = "session"
        static let darkWebsites = "darkWebsites"
        static let groups = "tabGroups"
        static let reading = "readingList"
    }

    init() {
        let defaults = UserDefaults.standard
        engine = SearchEngine(rawValue: defaults.string(forKey: Keys.engine) ?? "") ?? .duckDuckGo
        blockAds = defaults.object(forKey: Keys.blockAds) as? Bool ?? true
        sleepAfterMinutes = defaults.object(forKey: Keys.sleepAfter) as? Int ?? 30
        darkWebsites = defaults.bool(forKey: Keys.darkWebsites)
        groups = defaults.stringArray(forKey: Keys.groups) ?? []
        currentGroup = ""
        hiddenElements = Self.load([String: [String]].self, key: Keys.hidden) ?? [:]
        zoomLevels = Self.load([String: Double].self, key: Keys.zoom) ?? [:]
        privateDataStore = .nonPersistent()
        bookmarks = Self.load([Bookmark].self, key: Keys.bookmarks) ?? Bookmark.defaults
        history = Self.load([HistoryItem].self, key: Keys.history) ?? []
        readingList = Self.load([ReadingItem].self, key: Keys.reading) ?? []

        restoreSession()
        Task {
            await compileContentRules()
            await loadBlockLists()
        }

        // Put idle background tabs to sleep, and all of them if iOS runs low on memory.
        Timer.publish(every: 60, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.sleepIdleTabs() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sleepIdleTabs(force: true) }
            .store(in: &cancellables)
    }

    var currentTab: BrowserTab? {
        tabs.first { $0.id == currentTabID } ?? tabs.first
    }

    // MARK: Tabs

    private func makeConfiguration(isPrivate: Bool) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = isPrivate ? privateDataStore : .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.allowsPictureInPictureMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.defaultWebpagePreferences.preferredContentMode = .recommended
        configuration.upgradeKnownHostsToHTTPS = true
        // Identify as Safari, so sites like Google allow signing in.
        #if targetEnvironment(macCatalyst)
        // On the Mac the page sees a Mac, so it gets the desktop site.
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        #else
        let major = UIDevice.current.systemVersion.split(separator: ".").first ?? "18"
        configuration.applicationNameForUserAgent = "Version/\(major).0 Mobile/15E148 Safari/604.1"
        #endif
        install(on: configuration.userContentController)
        return configuration
    }

    /// The tabs shown together: private ones, or the normal ones in the current group.
    func visibleTabs(isPrivate: Bool) -> [BrowserTab] {
        tabs.filter { $0.isPrivate == isPrivate && (isPrivate || $0.group == currentGroup) }
    }

    @discardableResult
    func newTab(isPrivate: Bool = false, url: URL? = nil) -> BrowserTab {
        let tab = BrowserTab(configuration: makeConfiguration(isPrivate: isPrivate), isPrivate: isPrivate, store: self, group: currentGroup)
        Haptics.tap()
        tabs.append(tab)
        currentTabID = tab.id
        if let url { tab.load(url) }
        saveSession()
        return tab
    }

    /// A link that opens a new window becomes a tab right after the one it came from.
    func openTabForPopup(configuration: WKWebViewConfiguration, opener: BrowserTab) -> BrowserTab {
        let tab = BrowserTab(configuration: configuration, isPrivate: opener.isPrivate, store: self, group: opener.group)
        tab.opener = opener
        if let index = tabs.firstIndex(where: { $0.id == opener.id }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        currentTabID = tab.id
        return tab
    }

    /// "Open in New Tab" from a link: the tab opens next to this one, and you stay where you are.
    func openInBackground(_ url: URL, from opener: BrowserTab?) {
        let isPrivate = opener?.isPrivate ?? false
        let tab = BrowserTab(configuration: makeConfiguration(isPrivate: isPrivate), isPrivate: isPrivate, store: self,
                             restoring: url, group: opener?.group ?? currentGroup)
        if let opener, let index = tabs.firstIndex(where: { $0.id == opener.id }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
        Haptics.tap()
        saveSession()
    }

    /// A tab brought over from another device (loads when opened).
    func openSynced(_ url: URL, group: String) {
        tabs.append(BrowserTab(configuration: makeConfiguration(isPrivate: false), isPrivate: false, store: self,
                               restoring: url, group: group))
        saveSession()
    }

    /// Swipe the address bar: the next or previous tab.
    func switchTab(by offset: Int) {
        guard let current = currentTab else { return }
        let list = visibleTabs(isPrivate: current.isPrivate)
        guard let index = list.firstIndex(where: { $0.id == current.id }) else { return }
        let next = index + offset
        guard list.indices.contains(next) else {
            Haptics.tap(.rigid)
            return
        }
        Haptics.select()
        select(list[next])
    }

    func select(_ tab: BrowserTab) {
        if !tab.isPrivate && tab.group != currentGroup { currentGroup = tab.group }
        currentTabID = tab.id
        tab.activate()
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        Haptics.tap()
        if tab.isPickingElement { tab.cancelPicking() }
        tab.webView.stopLoading()
        tab.webView.removeFromSuperview()
        tabs.remove(at: index)

        if !tab.isPrivate, let url = tab.url {
            closedTabs.append(SavedTab(url: url, title: tab.title))
            if closedTabs.count > 25 { closedTabs.removeFirst() }
        }
        // Closing the last private tab throws away its cookies and data.
        if tab.isPrivate && !tabs.contains(where: \.isPrivate) {
            privateDataStore = .nonPersistent()
        }

        if currentTabID == tab.id {
            if let opener = tab.opener, tabs.contains(where: { $0.id == opener.id }) {
                select(opener)
            } else if let next = nearestTab(to: index, isPrivate: tab.isPrivate) {
                select(next)
            } else {
                currentTabID = nil
            }
        }
        if tabs.isEmpty || (currentTabID == nil && visibleTabs(isPrivate: false).isEmpty) { newTab() }
        saveSession()
    }

    private func nearestTab(to index: Int, isPrivate: Bool) -> BrowserTab? {
        let fits: (BrowserTab) -> Bool = { $0.isPrivate == isPrivate && (isPrivate || $0.group == self.currentGroup) }
        let after = tabs[min(index, tabs.count)...].first(where: fits)
        let before = tabs[..<min(index, tabs.count)].last(where: fits)
        return after ?? before ?? (isPrivate ? visibleTabs(isPrivate: false).last : nil)
    }

    func closeCurrentTab() {
        if let tab = currentTab { close(tab) }
    }

    func closeAll(isPrivate: Bool) {
        for tab in visibleTabs(isPrivate: isPrivate) { close(tab) }
    }

    // MARK: Tab groups

    func switchGroup(_ name: String) {
        guard name == "" || groups.contains(name) else { return }
        currentGroup = name
        Haptics.select()
        if let last = visibleTabs(isPrivate: false).max(by: { $0.lastViewed < $1.lastViewed }) {
            select(last)
        } else {
            newTab()
        }
        saveSession()
    }

    func addGroup(_ raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !groups.contains(name) { groups.append(name) }
        switchGroup(name)
    }

    func renameGroup(_ old: String, to raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !old.isEmpty, let index = groups.firstIndex(of: old), !groups.contains(name) else { return }
        groups[index] = name
        for tab in tabs where tab.group == old { tab.group = name }
        if currentGroup == old { currentGroup = name }
        saveSession()
    }

    /// Deletes a group. Its tabs move to the main group, or close if `closeTabs`.
    func deleteGroup(_ name: String, closeTabs: Bool) {
        guard !name.isEmpty else { return }
        let inGroup = tabs.filter { !$0.isPrivate && $0.group == name }
        groups.removeAll { $0 == name }
        if closeTabs {
            if currentGroup == name { currentGroup = "" }
            for tab in inGroup { close(tab) }
        } else {
            for tab in inGroup { tab.group = "" }
        }
        if currentGroup == name { switchGroup("") }
        saveSession()
    }

    func tabCount(in group: String) -> Int {
        tabs.filter { !$0.isPrivate && $0.group == group }.count
    }

    func reopenClosedTab() {
        guard let saved = closedTabs.popLast() else { return }
        newTab(url: saved.url)
    }

    private func sleepIdleTabs(force: Bool = false) {
        guard force || sleepAfterMinutes > 0 else { return }
        let cutoff = Date.now.addingTimeInterval(-Double(sleepAfterMinutes) * 60)
        for tab in tabs where tab.id != currentTab?.id && !tab.isAsleep {
            if force || tab.lastViewed < cutoff { tab.sleep() }
        }
    }

    // MARK: Links from the widget (atlas://search, atlas://new, atlas://private, atlas://open?url=…)

    func handle(_ link: URL) {
        guard link.scheme == "atlas" else { return }
        switch link.host() ?? "" {
        case "new":
            newTab()
        case "private":
            newTab(isPrivate: true)
        case "open":
            if let s = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
               let url = URL(string: s), url.scheme?.hasPrefix("http") == true {
                newTab(url: url)
            }
        default:
            // "search": a fresh tab with the keyboard up.
            if let tab = currentTab, tab.url == nil, !tab.isPrivate { select(tab) } else { newTab() }
            focusAddressToken += 1
        }
    }

    // MARK: Navigation

    func resolve(_ input: String) -> URL? {
        if let match = SiteShortcut.match(input), let url = match.0.url(for: match.1) {
            return url
        }
        return engine.url(from: input)
    }

    /// Text for the top suggestion row, e.g. "Search YouTube" for "yt lofi".
    func shortcutDescription(for input: String) -> String? {
        if let match = SiteShortcut.match(input) { return "Search \(match.0.name)" }
        if let url = engine.url(from: input), engine.query(in: url) == nil { return "Go to \(url.displayHost)" }
        return nil
    }

    func submit(_ input: String) {
        guard let url = resolve(input) else { return }
        open(url)
    }

    func open(_ url: URL) {
        guard let tab = currentTab else {
            newTab(url: url)
            return
        }
        tab.load(url)
    }

    // MARK: Bookmarks & history

    func isBookmarked(_ url: URL?) -> Bool {
        guard let url else { return false }
        return bookmarks.contains { $0.url == url }
    }

    func toggleBookmark(for tab: BrowserTab) {
        guard let url = tab.url else { return }
        if let index = bookmarks.firstIndex(where: { $0.url == url }) {
            bookmarks.remove(at: index)
        } else {
            let title = tab.title.isEmpty ? url.displayHost : tab.title
            bookmarks.append(Bookmark(title: title, url: url))
            Haptics.success()
        }
    }

    // MARK: Reading list

    func isInReadingList(_ url: URL?) -> Bool {
        guard let url else { return false }
        return readingList.contains { $0.url == url }
    }

    func saveForLater(_ tab: BrowserTab) {
        guard let url = tab.url, url.scheme?.hasPrefix("http") == true, !tab.isPrivate else { return }
        readingList.removeAll { $0.url == url }
        readingList.insert(ReadingItem(title: tab.title.isEmpty ? url.displayHost : tab.title, url: url), at: 0)
        if readingList.count > 200 { readingList.removeLast(readingList.count - 200) }
        Haptics.success()
    }

    func openReading(_ item: ReadingItem) {
        if let i = readingList.firstIndex(where: { $0.id == item.id }) { readingList[i].read = true }
        open(item.url)
    }

    /// Sites you keep coming back to (3+ visits), not already in favorites.
    func mostVisited(limit: Int = 4) -> [URL] {
        let favHosts = Set(bookmarks.map(\.url.displayHost))
        var counts: [String: Int] = [:]
        var newest: [String: URL] = [:]
        for item in history {
            let host = item.url.displayHost
            guard !favHosts.contains(host) else { continue }
            counts[host, default: 0] += 1
            if newest[host] == nil { newest[host] = item.url }
        }
        return counts.filter { $0.value >= 3 }.sorted { $0.value > $1.value }.prefix(limit).compactMap { newest[$0.key] }
    }

    /// Adds the links from a bookmarks file exported by another browser to favorites. Returns how many were new.
    func importBookmarks(html: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: #"<a\s[^>]*href="([^"]+)"[^>]*>(.*?)</a>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return 0 }
        var have = Set(bookmarks.map(\.url.absoluteString))
        var added: [Bookmark] = []
        for m in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard added.count < 150, let ur = Range(m.range(at: 1), in: html), let tr = Range(m.range(at: 2), in: html) else { continue }
            let link = Self.decode(String(html[ur]))
            guard let url = URL(string: link), url.scheme?.hasPrefix("http") == true, have.insert(link).inserted else { continue }
            let name = Self.decode(String(html[tr]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)).trimmingCharacters(in: .whitespacesAndNewlines)
            added.append(Bookmark(title: String((name.isEmpty ? url.displayHost : name).prefix(60)), url: url))
        }
        if !added.isEmpty { bookmarks.append(contentsOf: added) }
        return added.count
    }

    private static func decode(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
    }

    func recordVisit(url: URL, title: String) {
        guard url.scheme?.hasPrefix("http") == true else { return }
        if let index = history.prefix(20).firstIndex(where: { $0.url == url }) {
            var item = history.remove(at: index)
            item.title = title
            item.date = .now
            history.insert(item, at: 0)
            return
        }
        history.insert(HistoryItem(title: title, url: url), at: 0)
        if history.count > 1000 {
            history.removeLast(history.count - 1000)
        }
    }

    func clearHistory() {
        history.removeAll()
    }

    func clearWebsiteData() async {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast)
    }

    /// History changes on every page load; write it out at most once every couple of seconds.
    private func scheduleHistorySave() {
        historySaveTask?.cancel()
        historySaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.persist(self.history, key: Keys.history)
        }
    }

    // MARK: Per-site settings

    private func siteKey(_ url: URL?) -> String? {
        guard let url, url.host() != nil else { return nil }
        return url.displayHost
    }

    func zoom(for url: URL?) -> CGFloat {
        guard let key = siteKey(url) else { return 1 }
        return CGFloat(zoomLevels[key] ?? 1)
    }

    func setZoom(_ zoom: CGFloat, for url: URL) {
        guard let key = siteKey(url) else { return }
        zoomLevels[key] = abs(zoom - 1) < 0.01 ? nil : Double(zoom)
        persist(zoomLevels, key: Keys.zoom)
    }

    func resetZoom() {
        zoomLevels = [:]
        persist(zoomLevels, key: Keys.zoom)
        tabs.forEach { $0.applyZoom() }
    }

    func hideElement(_ selector: String, on url: URL) {
        guard let key = siteKey(url) else { return }
        var list = hiddenElements[key] ?? []
        guard !list.contains(selector) else { return }
        list.append(selector)
        hiddenElements[key] = list
    }

    func hiddenCount(on url: URL?) -> Int {
        guard let key = siteKey(url) else { return 0 }
        return hiddenElements[key]?.count ?? 0
    }

    func showHiddenElements(on url: URL) {
        guard let key = siteKey(url) else { return }
        hiddenElements[key] = nil
        currentTab?.reload()
    }

    func resetHiddenElements() {
        hiddenElements = [:]
    }

    // MARK: Content rules & page scripts

    private func compileContentRules() async {
        guard let list = try? await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: ContentBlocker.identifier,
            encodedContentRuleList: ContentBlocker.rulesJSON
        ) else { return }
        ruleList = list
        applyContentRules()
    }

    /// EasyList + EasyPrivacy: use the last download right away, and fetch a fresh one once a week.
    private func loadBlockLists() async {
        if let list = await FilterLists.shared.compiled() {
            easyList = list
            applyContentRules()
        }
        if FilterLists.shared.isStale { await updateBlockLists() }
    }

    func updateBlockLists() async {
        if let list = await FilterLists.shared.update() {
            easyList = list
            applyContentRules()
        }
    }

    private func addRules(to controller: WKUserContentController) {
        guard blockAds else { return }
        if let ruleList { controller.add(ruleList) }
        if let easyList { controller.add(easyList) }
    }

    private func install(on controller: WKUserContentController) {
        addRules(to: controller)
        addScripts(to: controller)
    }

    private func addScripts(to controller: WKUserContentController) {
        // Music and videos keep playing in the background and in picture-in-picture.
        controller.addUserScript(WKUserScript(source: PageScripts.keepPlaying, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true, in: .page))
        if darkWebsites {
            controller.addUserScript(WKUserScript(source: PageScripts.darkMode, injectionTime: .atDocumentStart,
                                                  forMainFrameOnly: true, in: .defaultClient))
        }
        if !hiddenElements.isEmpty {
            controller.addUserScript(WKUserScript(
                source: PageScripts.hiddenElementsScript(hiddenElements),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
                in: .defaultClient
            ))
        }
    }

    private func applyContentRules() {
        for tab in tabs {
            let controller = tab.webView.configuration.userContentController
            controller.removeAllContentRuleLists()
            addRules(to: controller)
        }
    }

    private func applyUserScripts() {
        for tab in tabs {
            let controller = tab.webView.configuration.userContentController
            controller.removeAllUserScripts()
            addScripts(to: controller)
        }
    }

    // MARK: Saving

    func saveSession() {
        let normalTabs = tabs.filter { !$0.isPrivate && $0.url != nil }
        let saved = normalTabs.compactMap { tab in
            tab.url.map { SavedTab(url: $0, title: tab.title, group: tab.group.isEmpty ? nil : tab.group) }
        }
        let selected = normalTabs.firstIndex { $0.id == currentTabID }
        persist(SavedSession(tabs: saved, selectedIndex: selected, group: currentGroup), key: Keys.session)
        historySaveTask?.cancel()
        persist(history, key: Keys.history)
    }

    private func restoreSession() {
        if let session = Self.load(SavedSession.self, key: Keys.session) {
            for saved in session.tabs {
                tabs.append(BrowserTab(
                    configuration: makeConfiguration(isPrivate: false),
                    isPrivate: false,
                    store: self,
                    restoring: saved.url,
                    restoredTitle: saved.title,
                    group: groups.contains(saved.group ?? "") ? (saved.group ?? "") : ""
                ))
            }
            if let group = session.group, groups.contains(group) { currentGroup = group }
            if let index = session.selectedIndex, tabs.indices.contains(index) {
                select(tabs[index])
            } else if let last = visibleTabs(isPrivate: false).last ?? tabs.last {
                select(last)
            }
        }
        if tabs.isEmpty { newTab() }
    }

    private func persist<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
