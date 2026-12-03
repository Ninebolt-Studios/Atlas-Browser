import Foundation
import WebKit

/// The big ad blocker: EasyList + EasyPrivacy (the lists uBlock Origin and Adblock Plus use),
/// downloaded on the device, turned into WebKit content rules and refreshed once a week.
/// Nothing is bundled, so the app stays tiny; until the first download the small built-in list is used.
@MainActor
final class FilterLists: ObservableObject {
    static let shared = FilterLists()
    static let identifier = "AtlasEasyList-v1"

    @Published private(set) var ruleCount: Int
    @Published private(set) var updatedAt: Date?
    @Published private(set) var isUpdating = false
    @Published private(set) var lastError: String?

    private let defaults = UserDefaults.standard
    private static let sources = [
        ["https://easylist.to/easylist/easylist.txt", "https://easylist-downloads.adblockplus.org/easylist.txt"],
        ["https://easylist.to/easylist/easyprivacy.txt", "https://easylist-downloads.adblockplus.org/easyprivacy.txt"]
    ]

    private init() {
        ruleCount = defaults.integer(forKey: "filterRuleCount")
        let at = defaults.double(forKey: "filterUpdatedAt")
        updatedAt = at > 0 ? Date(timeIntervalSince1970: at) : nil
    }

    /// The compiled list from an earlier download, if there is one.
    func compiled() async -> WKContentRuleList? {
        guard ruleCount > 0 else { return nil }
        return try? await WKContentRuleListStore.default().contentRuleList(forIdentifier: Self.identifier)
    }

    var isStale: Bool {
        guard let updatedAt else { return true }
        return Date.now.timeIntervalSince(updatedAt) > 7 * 24 * 3600
    }

    /// Downloads and compiles the lists. Returns the new rule list, or nil if anything failed (the old one stays).
    func update() async -> WKContentRuleList? {
        guard !isUpdating else { return nil }
        isUpdating = true
        lastError = nil
        defer { isUpdating = false }

        var texts: [String] = []
        for mirrors in Self.sources {
            var got: String?
            for s in mirrors {
                guard let url = URL(string: s) else { continue }
                var req = URLRequest(url: url, timeoutInterval: 40)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                if let (data, res) = try? await URLSession.shared.data(for: req),
                   (res as? HTTPURLResponse)?.statusCode == 200,
                   let text = String(data: data, encoding: .utf8), text.contains("[Adblock") {
                    got = text
                    break
                }
            }
            guard let got else { lastError = "Couldn't download the block lists."; return nil }
            texts.append(got)
        }

        // Converting ~100k lines takes a moment; keep it off the main thread.
        let (json, count) = await Task.detached(priority: .utility) { FilterConverter.convert(texts) }.value
        guard count > 0 else { lastError = "The block lists were empty."; return nil }
        do {
            let list = try await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: Self.identifier, encodedContentRuleList: json)
            ruleCount = count
            updatedAt = .now
            defaults.set(count, forKey: "filterRuleCount")
            defaults.set(Date.now.timeIntervalSince1970, forKey: "filterUpdatedAt")
            return list
        } catch {
            lastError = "Couldn't build the block lists."
            return nil
        }
    }
}

/// Turns Adblock Plus–style filter lists into WebKit content-blocker JSON.
/// Only rules that map exactly onto WebKit are kept; anything fancy (regex rules, scriptlets,
/// redirects, procedural cosmetics) is skipped, so the compiled list never fails to build.
enum FilterConverter {
    private static let maxRules = 140_000
    private static let typeMap: [String: String] = [
        "script": "script", "image": "image", "stylesheet": "style-sheet", "font": "font",
        "media": "media", "xmlhttprequest": "raw", "websocket": "raw", "ping": "raw",
        "other": "raw", "subdocument": "document", "popup": "popup", "object": "raw"
    ]
    private static let safeChars = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._/~:=&%-,;@!+")

    nonisolated static func convert(_ texts: [String]) -> (String, Int) {
        var blocks: [[String: Any]] = []
        var allows: [[String: Any]] = []
        var genericHide: [String] = []
        var siteHide: [String: [String]] = [:]

        for text in texts {
            text.enumerateLines { raw, _ in
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("!"), !line.hasPrefix("["), line.allSatisfy(\.isASCII) else { return }

                if let r = line.range(of: "##") {
                    let domains = String(line[..<r.lowerBound])
                    let selector = String(line[r.upperBound...])
                    guard selectorIsSafe(selector) else { return }
                    if domains.isEmpty {
                        genericHide.append(selector)
                    } else {
                        let list = domains.split(separator: ",").map(String.init)
                        guard !list.contains(where: { $0.hasPrefix("~") || $0.contains("*") }) else { return }
                        siteHide[list.sorted().joined(separator: ","), default: []].append(selector)
                    }
                    return
                }
                if line.contains("#@#") || line.contains("#?#") || line.contains("#$#") || line.contains("#%#") || line.contains("#@$#") { return }

                var rule = line
                let isAllow = rule.hasPrefix("@@")
                if isAllow { rule.removeFirst(2) }
                var options: [String] = []
                if let dollar = rule.lastIndex(of: "$"), !rule.hasPrefix("/") {
                    options = rule[rule.index(after: dollar)...].split(separator: ",").map { String($0).lowercased() }
                    rule = String(rule[..<dollar])
                }
                guard let trigger = trigger(for: rule, options: options, isAllow: isAllow) else { return }
                if isAllow {
                    allows.append(["trigger": trigger, "action": ["type": "ignore-previous-rules"]])
                } else {
                    blocks.append(["trigger": trigger, "action": ["type": "block"]])
                }
            }
        }

        var rules: [[String: Any]] = []
        rules.reserveCapacity(min(maxRules, blocks.count + allows.count + 600))
        // Page-hiding rules first, in batches (one rule per few hundred selectors keeps WebKit fast).
        let generic = Array(Set(genericHide)).sorted()
        for start in stride(from: 0, to: generic.count, by: 400) {
            let batch = generic[start..<min(start + 400, generic.count)]
            rules.append(["trigger": ["url-filter": ".*"], "action": ["type": "css-display-none", "selector": batch.joined(separator: ",")]])
        }
        for (domains, selectors) in siteHide {
            let ifDomain = domains.split(separator: ",").map { "*" + $0.lowercased() }
            for start in stride(from: 0, to: selectors.count, by: 200) {
                let batch = selectors[start..<min(start + 200, selectors.count)]
                rules.append(["trigger": ["url-filter": ".*", "if-domain": ifDomain], "action": ["type": "css-display-none", "selector": batch.joined(separator: ",")]])
            }
        }
        let room = maxRules - rules.count - min(allows.count, 20_000)
        rules.append(contentsOf: blocks.prefix(max(0, room)))
        // Exceptions must come after the rules they undo.
        rules.append(contentsOf: allows.prefix(20_000))

        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return (String(decoding: data, as: UTF8.self), rules.count)
    }

    private static func selectorIsSafe(_ s: String) -> Bool {
        // No procedural (:has-text, :-abp-…) or overly long selectors; WebKit rejects the whole list on one bad selector.
        !s.isEmpty && s.count < 300 && !s.contains(":-abp") && !s.contains(":has") && !s.contains(":contains")
            && !s.contains(":xpath") && !s.contains(":matches-") && !s.contains(":upward") && !s.contains(":remove")
            && !s.contains(":style") && !s.contains(":min-text") && !s.contains(":watch") && !s.contains("{")
            && !s.contains("\\") && !s.hasPrefix("+js")
    }

    private static func trigger(for pattern: String, options: [String], isAllow: Bool) -> [String: Any]? {
        guard let filter = urlFilter(pattern) else { return nil }
        var trigger: [String: Any] = ["url-filter": filter]
        var types: [String] = []
        var ifDomains: [String] = []
        var unlessDomains: [String] = []
        for option in options {
            var name = option
            let negated = name.hasPrefix("~")
            if negated { name.removeFirst() }
            switch name {
            case "third-party", "3p":
                trigger["load-type"] = [negated ? "first-party" : "third-party"]
            case "first-party", "1p":
                trigger["load-type"] = [negated ? "third-party" : "first-party"]
            case "match-case":
                trigger["url-filter-is-case-sensitive"] = true
            case _ where name.hasPrefix("domain="):
                for d in name.dropFirst(7).split(separator: "|") {
                    if d.hasPrefix("~") { unlessDomains.append("*" + d.dropFirst()) } else { ifDomains.append("*" + d) }
                }
            case "document", "elemhide", "generichide", "ehide", "ghide", "doc":
                // Exceptions that switch blocking off for a whole site.
                guard isAllow else { return nil }
                types.append("document")
            default:
                if negated { return nil }
                guard let mapped = typeMap[name] else { return nil }   // redirect, csp, removeparam, … → skip the rule
                types.append(mapped)
            }
        }
        if !ifDomains.isEmpty && !unlessDomains.isEmpty { return nil }
        if ifDomains.contains(where: { $0.contains("*") && $0.dropFirst().contains("*") }) { return nil }
        if !ifDomains.isEmpty { trigger["if-domain"] = ifDomains }
        if !unlessDomains.isEmpty { trigger["unless-domain"] = unlessDomains }
        if !types.isEmpty { trigger["resource-type"] = Array(Set(types)) }
        return trigger
    }

    /// Converts an ABP pattern to the small regex subset WebKit accepts, or nil if it can't be done safely.
    private static func urlFilter(_ pattern: String) -> String? {
        var p = Substring(pattern)
        guard !p.isEmpty, !p.hasPrefix("/") else { return nil }
        var out = ""
        if p.hasPrefix("||") {
            out = "^[^:]+://+([^:/]+\\.)?"
            p = p.dropFirst(2)
        } else if p.hasPrefix("|") {
            out = "^"
            p = p.dropFirst()
        }
        var endAnchor = false
        if p.hasSuffix("|") { endAnchor = true; p = p.dropLast() }
        guard p.count >= 3 else { return nil }
        for ch in p {
            switch ch {
            case "*": out += ".*"
            case "^": out += "[/:?=&]"
            case ".", "+", "?": out += "\\" + String(ch)
            case "(", ")", "[", "]", "{", "}", "$", "|": return nil
            default:
                guard safeChars.contains(ch) else { return nil }
                out.append(ch)
            }
        }
        if endAnchor { out += "$" }
        return out
    }
}
