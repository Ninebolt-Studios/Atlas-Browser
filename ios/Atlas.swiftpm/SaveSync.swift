import Foundation
import CryptoKit
import CommonCrypto
import Security
import UIKit
import SwiftUI

/// Auto-save: the same end-to-end encrypted saves the web, Android, Mac and Windows apps use.
/// A save is unlocked by a save name + password. The server only ever sees a hash of them
/// (the vault id) and data encrypted with a key made from them.
@MainActor
final class SaveSync: ObservableObject {
    static let shared = SaveSync()
    static let server = "https://atlas-sync.browser-atlas.workers.dev"

    @Published private(set) var saveName: String
    @Published private(set) var lastSaved: Date?
    @Published private(set) var isOn: Bool

    private let defaults = UserDefaults.standard
    private var key: (secret: String, id: String, key: SymmetricKey)?
    private var running = false

    struct SaveError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private init() {
        saveName = defaults.string(forKey: "saveName") ?? ""
        isOn = Keychain.read() != nil
        let at = defaults.double(forKey: "syncAt")
        lastSaved = at > 0 ? Date(timeIntervalSince1970: at / 1000) : nil
        // People who used Atlas before setup existed shouldn't have to go through it.
        if defaults.object(forKey: "setupDone") == nil {
            let hasBookmarks = defaults.object(forKey: "bookmarks") != nil
            let hasHistory = ((try? JSONDecoder().decode([HistoryItem].self, from: defaults.data(forKey: "history") ?? Data())) ?? []).isEmpty == false
            let hasTabs = ((try? JSONDecoder().decode(SavedSession.self, from: defaults.data(forKey: "session") ?? Data()))?.tabs.isEmpty == false)
            if hasBookmarks || hasHistory || hasTabs { defaults.set(true, forKey: "setupDone") }
        }
    }

    // MARK: Making and loading saves

    static func secret(name: String, password: String) -> String {
        "u:" + name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() + "\n" + password
    }

    /// Opens an existing save on this device: its favorites, settings and tabs come here.
    func load(name: String, password: String, store: BrowserStore) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !password.isEmpty else { throw SaveError(message: "Type your save name and password.") }
        let k = await keyFor(Self.secret(name: name, password: password))
        let vault: Vault?
        do { vault = try await get(k.id) } catch { throw SaveError(message: "Couldn't reach your save. Check your internet and try again.") }
        guard let vault else { throw SaveError(message: "No save with that name and password. Check them and try again.") }
        guard let snapshot = try? unseal(vault.data, k.key) else { throw SaveError(message: "That didn't unlock the save. Check your password.") }
        turnOn(secret: k.secret, name: name)
        key = k
        apply(snapshot, updated: vault.updated, store: store, openTabs: true)
    }

    /// Whether a save with this name and password already exists.
    func exists(name: String, password: String) async throws -> Bool {
        let k = await keyFor(Self.secret(name: name, password: password))
        do { return try await get(k.id) != nil } catch { throw SaveError(message: "Couldn't reach saves. Check your internet and try again.") }
    }

    /// Starts a new save with what's on this device.
    func make(name: String, password: String, store: BrowserStore) async throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 3 else { throw SaveError(message: "Use at least 3 letters for the save name.") }
        guard password.count >= 6 else { throw SaveError(message: "Use at least 6 characters for the password.") }
        if try await exists(name: name, password: password) {
            throw SaveError(message: "You already have a save called \"\(name)\". Choose Continue from a save to open it, or pick a different name.")
        }
        let k = await keyFor(Self.secret(name: name, password: password))
        turnOn(secret: k.secret, name: name)
        key = k
        defaults.set(now(), forKey: "changedAt")
        defaults.set(signature(store), forKey: "saveSig")
        await push(store)
    }

    func turnOff() {
        Keychain.delete()
        key = nil
        isOn = false
        saveName = ""
        defaults.removeObject(forKey: "saveName")
    }

    private func turnOn(secret: String, name: String) {
        Keychain.save(secret)
        defaults.set(name, forKey: "saveName")
        saveName = name
        isOn = true
    }

    // MARK: Syncing

    /// Gets newer changes from other devices, or sends this device's changes up.
    func sync(_ store: BrowserStore) async {
        guard !running, let secret = Keychain.read() else { return }
        running = true
        defer { running = false }
        noteChanges(store)
        let k = await keyFor(secret)
        guard let remote = try? await get(k.id) else {
            // No save on the server yet (or offline): try sending ours.
            await push(store, k)
            return
        }
        let local = defaults.double(forKey: "changedAt")
        if remote.updated > local && remote.updated != defaults.double(forKey: "syncAt") {
            if let d = try? unseal(remote.data, k.key) { apply(d, updated: remote.updated, store: store, openTabs: false) }
        } else if local > remote.updated {
            await push(store, k)
        } else {
            markSaved(remote.updated)
        }
    }

    private func push(_ store: BrowserStore, _ given: (secret: String, id: String, key: SymmetricKey)? = nil) async {
        guard let secret = Keychain.read() else { return }
        let k: (secret: String, id: String, key: SymmetricKey)
        if let given { k = given } else { k = await keyFor(secret) }
        let updated = defaults.double(forKey: "changedAt") > 0 ? defaults.double(forKey: "changedAt") : now()
        let snap = snapshot(store)
        guard let sealed = try? seal(snap, k.key) else { return }
        var req = URLRequest(url: URL(string: "\(Self.server)/v1/vault/\(k.id)")!)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["data": sealed, "updated": updated])
        guard let result = try? await URLSession.shared.data(for: req),
              let status = (result.1 as? HTTPURLResponse)?.statusCode else { return }
        let data = result.0
        if status == 409, let v = Vault(data), let d = try? unseal(v.data, k.key) {
            apply(d, updated: v.updated, store: store, openTabs: false)
        } else if status == 200 {
            defaults.set(try? JSONSerialization.data(withJSONObject: snap), forKey: "saveRemote")
            markSaved(updated)
        }
    }

    private func markSaved(_ updated: Double) {
        defaults.set(updated, forKey: "syncAt")
        lastSaved = Date(timeIntervalSince1970: updated / 1000)
    }

    /// Notices a change on this device (favorites, tabs, engine, wallpaper) since the last save.
    func noteChanges(_ store: BrowserStore) {
        let sig = signature(store)
        if sig != defaults.string(forKey: "saveSig") {
            defaults.set(sig, forKey: "saveSig")
            defaults.set(now(), forKey: "changedAt")
        }
    }

    private func signature(_ store: BrowserStore) -> String {
        let favs = store.bookmarks.map { $0.title + "|" + $0.url.absoluteString }.joined(separator: ",")
        let tabs = store.tabs.filter { !$0.isPrivate }.compactMap { t in t.url.map { $0.absoluteString + "@" + t.group } }.sorted().joined(separator: ",")
            + "#" + store.groups.joined(separator: ",")
        let wp = defaults.string(forKey: "wallpaper") ?? "wick"
        let reading = store.readingList.map { $0.url.absoluteString + ($0.read ? "+" : "") }.joined(separator: ",")
        return [favs, reading, store.engine.rawValue, wp, String(defaults.integer(forKey: "wallpaperVersion")), defaults.string(forKey: "accent") ?? "orange", tabs].joined(separator: "\n")
    }

    private func openURLs(_ store: BrowserStore) -> [String] {
        store.tabs.filter { !$0.isPrivate }.compactMap { $0.url?.absoluteString }.filter { $0.hasPrefix("http") }
    }

    private func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded() }

    // MARK: Snapshot ⇄ this device

    private static let engineKeys: [SearchEngine: String] = [.duckDuckGo: "ddg", .google: "google", .bing: "bing", .brave: "brave", .startpage: "startpage", .ecosia: "ecosia"]

    /// What this device has, merged over the last save so other devices' tabs and settings aren't lost.
    private func snapshot(_ store: BrowserStore) -> [String: Any] {
        var d = (defaults.data(forKey: "saveRemote").flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]) ?? [:]
        let t = now()
        let mine: [[String: Any]] = store.tabs.filter { !$0.isPrivate }.enumerated().compactMap { pair -> [String: Any]? in
            let i = pair.offset, tab = pair.element
            guard let url = tab.url, url.scheme?.hasPrefix("http") == true else { return nil }
            var item: [String: Any] = ["id": "i\(Int(t))\(i)", "kind": "site", "label": tab.title.isEmpty ? url.displayHost : tab.title, "url": url.absoluteString, "t": t]
            if !tab.group.isEmpty { item["group"] = tab.group }
            return item
        }
        let mineURLs = Set(mine.compactMap { $0["url"] as? String })
        let others = ((d["tabs"] as? [[String: Any]]) ?? []).filter { !mineURLs.contains(($0["url"] as? String) ?? "") }
        d["tabs"] = Array((mine + others).prefix(40))
        let recent: [[String: Any]] = store.history.prefix(40).map { ["kind": "site", "label": $0.title, "url": $0.url.absoluteString] }
        let oldRecent = ((d["recent"] as? [[String: Any]]) ?? []).filter { r in !recent.contains { ($0["url"] as? String) == (r["url"] as? String) } }
        d["recent"] = Array((recent + oldRecent).prefix(80))
        d["app"] = "atlas"
        d["v"] = 1
        d["at"] = t
        d["groups"] = store.groups
        d["favs"] = store.bookmarks.map { ["name": $0.title, "url": $0.url.absoluteString] }
        d["reading"] = store.readingList.map { r -> [String: Any] in
            var o: [String: Any] = ["url": r.url.absoluteString, "title": r.title, "t": (r.added.timeIntervalSince1970 * 1000).rounded()]
            if r.read { o["read"] = true }
            return o
        }
        d["engine"] = Self.engineKeys[store.engine] ?? "ddg"
        let wp = defaults.string(forKey: "wallpaper") ?? "wick"
        d["wp"] = wp
        d["accent"] = defaults.string(forKey: "accent") ?? "orange"
        d["wpimg"] = ""
        if wp == "photo", let data = try? Data(contentsOf: Wallpaper.photoURL), let small = Self.shrink(data) {
            d["wpimg"] = "data:image/jpeg;base64," + small.base64EncodedString()
        }
        return d
    }

    private static func shrink(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.7)
    }

    private func apply(_ d: [String: Any], updated: Double, store: BrowserStore, openTabs: Bool) {
        guard d["app"] as? String == "atlas" else { return }
        defaults.set(try? JSONSerialization.data(withJSONObject: d), forKey: "saveRemote")
        if let favs = d["favs"] as? [[String: Any]] {
            store.bookmarks = favs.compactMap { f in
                guard let s = f["url"] as? String, let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { return nil }
                let name = (f["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? url.displayHost
                return Bookmark(title: name, url: url)
            }
        }
        if let reading = d["reading"] as? [[String: Any]] {
            store.readingList = reading.prefix(200).compactMap { r in
                guard let s = r["url"] as? String, let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { return nil }
                let title = (r["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? url.displayHost
                let added = (r["t"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
                return ReadingItem(title: title, url: url, added: added, read: r["read"] as? Bool ?? false)
            }
        }
        if let g = d["groups"] as? [String] {
            var seen = Set<String>()
            let list = g.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
            if list != store.groups {
                for gone in store.groups where !list.contains(gone) { store.deleteGroup(gone, closeTabs: false) }
                store.groups = list
            }
        }
        if let e = d["engine"] as? String, let engine = Self.engineKeys.first(where: { $0.value == e })?.key, store.engine != engine {
            store.engine = engine
        }
        if let wp = d["wp"] as? String {
            if wp == "photo", let img = d["wpimg"] as? String, let comma = img.firstIndex(of: ","),
               let data = Data(base64Encoded: String(img[img.index(after: comma)...])), Wallpaper.savePhoto(data) {
                defaults.set("photo", forKey: "wallpaper")
                defaults.set(defaults.integer(forKey: "wallpaperVersion") + 1, forKey: "wallpaperVersion")
            } else if let preset = Wallpaper(rawValue: wp), preset != .photo {
                defaults.set(preset.rawValue, forKey: "wallpaper")
            }
        }
        if let a = d["accent"] as? String, Color.accentKeys.contains(a) {
            defaults.set(a, forKey: "accent")
        }
        if openTabs, let tabs = d["tabs"] as? [[String: Any]] {
            let have = Set(openURLs(store))
            let wanted = tabs.compactMap { t -> (String, String)? in
                guard let u = t["url"] as? String, u.hasPrefix("http"), !have.contains(u) else { return nil }
                let g = t["group"] as? String ?? ""
                return (u, store.groups.contains(g) ? g : "")
            }.prefix(20)
            let blank = store.currentTab.flatMap { $0.url == nil && !$0.isPrivate ? $0 : nil }
            for (i, pair) in Array(wanted).enumerated() {
                guard let url = URL(string: pair.0) else { continue }
                if i == 0, let blank, pair.1 == blank.group { blank.load(url) } else { store.openSynced(url, group: pair.1) }
            }
        }
        defaults.set(true, forKey: "setupDone")
        defaults.set(updated, forKey: "changedAt")
        defaults.set(signature(store), forKey: "saveSig")
        markSaved(updated)
    }

    // MARK: Crypto (matches the web app: PBKDF2-SHA256 150k → AES-256-GCM)

    private func keyFor(_ secret: String) async -> (secret: String, id: String, key: SymmetricKey) {
        if let key, key.secret == secret { return key }
        let made = await Task.detached(priority: .userInitiated) { () -> (String, SymmetricKey) in
            let id = SHA256.hash(data: Data(("atlas-vault:" + secret).utf8)).map { String(format: "%02x", $0) }.joined()
            return (id, Self.derive(secret))
        }.value
        let k = (secret: secret, id: made.0, key: made.1)
        key = k
        return k
    }

    nonisolated private static func derive(_ secret: String) -> SymmetricKey {
        let password = Array(secret.utf8)
        let salt = Array("atlas-sync-v1".utf8)
        var out = [UInt8](repeating: 0, count: 32)
        let status = password.withUnsafeBufferPointer { pw in
            pw.baseAddress!.withMemoryRebound(to: CChar.self, capacity: password.count) { pwPtr in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pwPtr, password.count, salt, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 150_000, &out, out.count)
            }
        }
        assert(Int(status) == kCCSuccess)
        return SymmetricKey(data: out)
    }

    private func seal(_ object: [String: Any], _ key: SymmetricKey) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: object)
        guard let combined = try AES.GCM.seal(json, using: key).combined else { throw SaveError(message: "Couldn't encrypt.") }
        return Self.b64url(combined)
    }

    private func unseal(_ text: String, _ key: SymmetricKey) throws -> [String: Any] {
        guard let data = Self.unb64url(text) else { throw SaveError(message: "Bad save data.") }
        let plain = try AES.GCM.open(try AES.GCM.SealedBox(combined: data), using: key)
        guard let object = try JSONSerialization.jsonObject(with: plain) as? [String: Any] else { throw SaveError(message: "Bad save data.") }
        return object
    }

    static func b64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func unb64url(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }

    // MARK: Server

    private struct Vault {
        let data: String
        let updated: Double
        init?(_ body: Data) {
            guard let o = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  let data = o["data"] as? String, let updated = (o["updated"] as? NSNumber)?.doubleValue else { return nil }
            self.data = data
            self.updated = updated
        }
    }

    /// The save on the server, or nil if there isn't one. Throws when the server can't be reached.
    private func get(_ id: String) async throws -> Vault? {
        var req = URLRequest(url: URL(string: "\(Self.server)/v1/vault/\(id)")!)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200, let v = Vault(data) else { throw SaveError(message: "Server error") }
        return v
    }
}

/// Keeps the save's name + password in the iOS Keychain instead of plain settings.
enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "com.ninebolt.atlas.save",
                                               kSecAttrAccount as String: "save"]

    static func save(_ secret: String) {
        delete()
        var add = query
        add[kSecValueData as String] = Data(secret.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
