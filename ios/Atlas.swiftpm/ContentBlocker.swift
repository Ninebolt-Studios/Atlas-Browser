import Foundation

/// A small built-in ad and tracker blocker (WebKit content rules).
/// It only blocks requests to these networks from *other* sites, so the
/// networks' own websites keep working.
enum ContentBlocker {
    static let identifier = "AtlasBlocker-v1"

    static let blockedDomains: [String] = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com",
        "google-analytics.com", "googletagmanager.com", "googletagservices.com",
        "adservice.google.com", "amazon-adsystem.com", "adnxs.com", "adsrvr.org",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com",
        "scorecardresearch.com", "quantserve.com", "rubiconproject.com",
        "pubmatic.com", "openx.net", "casalemedia.com", "moatads.com",
        "hotjar.com", "chartbeat.com", "connect.facebook.net", "ads-twitter.com",
        "analytics.twitter.com", "bat.bing.com", "yieldmo.com", "sharethrough.com",
        "smartadserver.com", "33across.com", "media.net", "adform.net",
        "advertising.com", "zedo.com", "popads.net", "propellerads.com",
        "mgid.com", "revcontent.com", "teads.tv", "indexww.com", "bidswitch.net",
        "mathtag.com", "crwdcntrl.net", "demdex.net", "everesttech.net",
        "omtrdc.net", "newrelic.com", "nr-data.net", "segment.io", "mixpanel.com",
        "fullstory.com", "clarity.ms", "branch.io", "adsafeprotected.com"
    ]

    static let hiddenSelectors = [
        ".adsbygoogle", "ins.adsbygoogle", "[id^='div-gpt-ad']", "[id^='google_ads_']",
        ".ad-banner", ".ad-slot", ".advertisement", ".sponsored-ad", "#taboola-below-article-thumbnails",
        ".OUTBRAIN"
    ]

    static var rulesJSON: String {
        var rules: [[String: Any]] = blockedDomains.map { domain in
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            return [
                "trigger": [
                    "url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[:/]",
                    "load-type": ["third-party"]
                ],
                "action": ["type": "block"]
            ]
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": ["type": "css-display-none", "selector": hiddenSelectors.joined(separator: ", ")]
        ])
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
