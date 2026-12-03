import Foundation

/// A small built-in ad and tracker blocker (WebKit content rules).
/// It only blocks requests to these networks from *other* sites, so the
/// networks' own websites keep working.
enum ContentBlocker {
    static let identifier = "AtlasBlocker-v2"

    static let blockedDomains: [String] = [
        // BLOCKLIST START (generated from tools/blocklist.txt by tools/blocklist.py)
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagmanager.com", "googletagservices.com", "adservice.google.com", "amazon-adsystem.com",
        "adnxs.com", "adsrvr.org", "criteo.com", "criteo.net",
        "taboola.com", "outbrain.com", "rubiconproject.com", "pubmatic.com",
        "openx.net", "casalemedia.com", "indexww.com", "bidswitch.net",
        "33across.com", "media.net", "adform.net", "advertising.com",
        "zedo.com", "popads.net", "propellerads.com", "mgid.com",
        "revcontent.com", "teads.tv", "yieldmo.com", "sharethrough.com",
        "smartadserver.com", "adroll.com", "contextweb.com", "gumgum.com",
        "lijit.com", "sovrn.com", "triplelift.com", "3lift.com",
        "sonobi.com", "spotxchange.com", "spotx.tv", "springserve.com",
        "tremorhub.com", "yieldlab.net", "adition.com", "smaato.net",
        "inmobi.com", "adcolony.com", "applovin.com", "vungle.com",
        "chartboost.com", "adzerk.net", "zemanta.com", "nativo.com",
        "onetag-sys.com", "emxdgt.com", "districtm.io", "id5-sync.com",
        "adsymptotic.com", "serving-sys.com", "flashtalking.com", "innovid.com",
        "doubleverify.com", "adsafeprotected.com", "moatads.com", "ads.yahoo.com",
        "analytics.yahoo.com", "ads.tiktok.com", "analytics.tiktok.com", "ads.linkedin.com",
        "px.ads.linkedin.com", "ads-twitter.com", "analytics.twitter.com", "ct.pinterest.com",
        "tr.snapchat.com", "sc-static.net", "connect.facebook.net", "bat.bing.com",
        "scorecardresearch.com", "quantserve.com", "quantcount.com", "crwdcntrl.net",
        "demdex.net", "everesttech.net", "omtrdc.net", "mathtag.com",
        "bluekai.com", "exelator.com", "krxd.net", "tapad.com",
        "agkn.com", "rlcdn.com", "liadm.com", "bidr.io",
        "adsco.re", "hotjar.com", "clarity.ms", "mouseflow.com",
        "crazyegg.com", "luckyorange.com", "inspectlet.com", "fullstory.com",
        "heapanalytics.com", "chartbeat.com", "api.amplitude.com", "api2.amplitude.com",
        "cdn.amplitude.com", "cdn.segment.com", "api.segment.io", "api-js.mixpanel.com",
        "cdn.mxpnl.com", "logx.optimizely.com", "js-agent.newrelic.com", "nr-data.net",
        "stats.wp.com", "pixel.wp.com"
        // BLOCKLIST END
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
