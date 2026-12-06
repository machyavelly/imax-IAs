import Foundation
import WebKit

/// Blocks ads and trackers in every web tab, the way AdGuard does in Safari:
/// WebKit content rules stop the requests before they leave the Mac, hide the
/// empty ad frames left behind, and a small script skips YouTube video ads.
final class AdBlocker: ObservableObject {

    static let shared = AdBlocker()

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "adBlockEnabled")
            rebuild()
        }
    }

    /// Sites where nothing is blocked, e.g. "example.com".
    @Published private(set) var allowed: [String] {
        didSet { UserDefaults.standard.set(allowed, forKey: "adBlockAllowed") }
    }

    @Published private(set) var ruleList: WKContentRuleList?
    @Published private(set) var ruleCount = 0
    private var compiling = false

    private init() {
        enabled = UserDefaults.standard.object(forKey: "adBlockEnabled") as? Bool ?? true
        allowed = UserDefaults.standard.stringArray(forKey: "adBlockAllowed") ?? []
        rebuild()
    }

    // MARK: Allow list

    func allow(_ text: String) {
        var host = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: host.contains("://") ? host : "https://" + host), let h = url.host { host = h }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        guard host.contains("."), !allowed.contains(host) else { return }
        allowed.append(host)
        allowed.sort()
        rebuild()
    }

    func disallow(_ host: String) {
        allowed.removeAll { $0 == host }
        rebuild()
    }

    func isAllowed(_ url: URL?) -> Bool {
        guard let host = url?.host?.lowercased() else { return false }
        return allowed.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func toggleAllowed(_ url: URL?) {
        guard let host = url?.host?.lowercased() else { return }
        if let match = allowed.first(where: { host == $0 || host.hasSuffix("." + $0) }) {
            disallow(match)
        } else {
            allow(host)
        }
    }

    // MARK: Rules

    private func rebuild() {
        guard enabled else {
            ruleList = nil
            ruleCount = 0
            DispatchQueue.main.async { WebViewPool.shared.applyContentRules() }
            return
        }
        let rules = makeRules()
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8) else { return }
        compiling = true
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "imax-adblock", encodedContentRuleList: json
        ) { [weak self] list, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.compiling = false
                if let error { AppLog.send("ad blocker: \(error.localizedDescription)") }
                self.ruleList = list
                self.ruleCount = list == nil ? 0 : rules.count
                WebViewPool.shared.applyContentRules()
            }
        }
    }

    private func makeRules() -> [[String: Any]] {
        var rules: [[String: Any]] = []

        for domain in AdBlockLists.domains {
            let escaped = domain.replacingOccurrences(of: ".", with: "\\.")
            rules.append([
                "trigger": ["url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[:/]"],
                "action": ["type": "block"]
            ])
        }
        for pattern in AdBlockLists.paths {
            rules.append([
                "trigger": ["url-filter": pattern],
                "action": ["type": "block"]
            ])
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": ["type": "css-display-none", "selector": AdBlockLists.cosmetic.joined(separator: ", ")]
        ])
        for (hosts, selectors) in AdBlockLists.siteCosmetic {
            rules.append([
                "trigger": ["url-filter": ".*", "if-domain": hosts.map { "*" + $0 }],
                "action": ["type": "css-display-none", "selector": selectors.joined(separator: ", ")]
            ])
        }
        // Never block what the app itself needs to work.
        let essentials = AdBlockLists.neverBlock + allowed
        rules.append([
            "trigger": ["url-filter": ".*", "if-domain": essentials.map { "*" + $0 }],
            "action": ["type": "ignore-previous-rules"]
        ])
        return rules
    }

    /// Skips the video ads YouTube plays inside its own player.
    static let youTubeScript = """
    (function () {
      if (location.hostname.indexOf('youtube.com') < 0) { return; }
      setInterval(function () {
        var player = document.querySelector('.html5-video-player');
        if (!player || !player.classList.contains('ad-showing')) { return; }
        var video = player.querySelector('video');
        if (video && isFinite(video.duration) && video.duration > 0) {
          video.muted = true;
          video.currentTime = video.duration;
        }
        var skip = document.querySelector('.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button');
        if (skip) { skip.click(); }
      }, 300);
    })();
    """
}

/// The filter lists: ad networks and trackers, as in AdGuard Base and
/// Tracking Protection, kept to what is safe on the sites people use here.
enum AdBlockLists {

    static let domains: [String] = [
        // Google ads and measurement
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagservices.com", "googletagmanager.com", "adservice.google.com", "pagead2.googlesyndication.com",
        "2mdn.net", "app-measurement.com", "imasdk.googleapis.com",
        // Ad exchanges and networks
        "adnxs.com", "adnxs-simple.com", "rubiconproject.com", "pubmatic.com", "openx.net", "openx.com",
        "criteo.com", "criteo.net", "casalemedia.com", "indexww.com", "smartadserver.com", "adform.net",
        "adsrvr.org", "amazon-adsystem.com", "media.net", "contextweb.com", "sharethrough.com",
        "triplelift.com", "3lift.com", "yieldmo.com", "gumgum.com", "teads.tv", "outbrain.com",
        "taboola.com", "revcontent.com", "mgid.com", "zemanta.com", "adroll.com", "bidswitch.net",
        "spotxchange.com", "spotx.tv", "springserve.com", "lijit.com", "sovrn.com", "districtm.io",
        "33across.com", "yieldlab.net", "adition.com", "adtech.de", "advertising.com",
        "bluekai.com", "exelator.com", "eyeota.net", "demdex.net", "everesttech.net", "mathtag.com",
        "mookie1.com", "turn.com", "rlcdn.com", "crwdcntrl.net", "tapad.com", "agkn.com",
        "adsymptotic.com", "serving-sys.com", "flashtalking.com", "innovid.com", "tremorhub.com",
        "unrulymedia.com", "adcolony.com", "applovin.com", "unityads.unity3d.com", "inmobi.com",
        "smaato.net", "mopub.com", "vungle.com", "chartboost.com", "propellerads.com", "popads.net",
        "popcash.net", "adsterra.com", "exoclick.com", "juicyads.com", "trafficjunky.net",
        "hilltopads.net", "adcash.com", "clickadu.com", "zedo.com", "infolinks.com", "bidvertiser.com",
        "admixer.net", "adskeeper.co.uk", "yandexadexchange.net", "an.yandex.ru", "adfox.ru",
        "moatads.com", "adsafeprotected.com", "doubleverify.com",
        // Trackers and analytics
        "scorecardresearch.com", "quantserve.com", "quantcount.com", "chartbeat.com", "chartbeat.net",
        "hotjar.com", "mouseflow.com", "fullstory.com", "crazyegg.com", "luckyorange.com",
        "clarity.ms", "newrelic.com", "nr-data.net", "segment.io", "mixpanel.com", "amplitude.com",
        "heap.io", "heapanalytics.com", "kissmetrics.com", "optimizely.com", "branch.io",
        "appsflyer.com", "adjust.com", "kochava.com", "omtrdc.net", "2o7.net", "krxd.net",
        "parsely.com", "comscore.com", "nielsen.com", "imrworldwide.com", "statcounter.com",
        "mc.yandex.ru", "top-fwz1.mail.ru", "tns-counter.ru",
        "bat.bing.com", "ads.linkedin.com", "snap.licdn.com", "ads-twitter.com", "static.ads-twitter.com",
        "analytics.tiktok.com", "ads.tiktok.com", "ads.pinterest.com", "ct.pinterest.com",
        "ads.reddit.com", "events.redditmedia.com", "pixel.quora.com",
        "tr.snapchat.com", "cdn.onesignal.com", "pushwoosh.com", "pushcrew.com",
        // Consent and ad-tech helpers that only serve ads
        "prebid.org", "adlightning.com", "confiant-integrations.net", "adthrive.com", "ezoic.net",
        "ezojs.com", "mediavine.com", "carbonads.com", "buysellads.com", "servedby-buysellads.com"
    ]

    /// Ad paths on sites that also serve real content from the same domain.
    static let paths: [String] = [
        // WebKit's rule syntax has no "a|b", so each path is its own rule.
        "^https?://([^/]+\\.)?youtube\\.com/pagead/",
        "^https?://([^/]+\\.)?youtube\\.com/ptracking",
        "^https?://([^/]+\\.)?youtube\\.com/api/stats/ads",
        "^https?://([^/]+\\.)?youtube\\.com/get_midroll_info",
        "^https?://([^/]+\\.)?youtube\\.com/.*[?&]ad_type=",
        "^https?://([^/]+\\.)?google\\.[a-z.]+/pagead/",
        "^https?://([^/]+\\.)?google\\.[a-z.]+/adsense/",
        "^https?://([^/]+\\.)?facebook\\.com/tr[/?]",
        "/prebid[.-][^/]*\\.js",
        "/ads\\.js",
        "/adsbygoogle\\.js"
    ]

    /// Containers left behind by blocked ads.
    static let cosmetic: [String] = [
        "ins.adsbygoogle", ".adsbygoogle", "[id^=\"google_ads_iframe\"]", "[id^=\"div-gpt-ad\"]",
        "div[data-google-query-id]", "iframe[src*=\"doubleclick.net\"]", "iframe[src*=\"googlesyndication\"]",
        "[id^=\"taboola-\"]", ".trc_related_container", ".OUTBRAIN", "[data-widget-id^=\"AR_\"]",
        ".ad-slot", ".ad-banner", ".ad-container", ".adsbox", ".advertisement", "#ad-banner",
        "[data-ad-slot]", "[data-ad-unit]", "amp-ad", "amp-embed[type=\"taboola\"]"
    ]

    static let siteCosmetic: [([String], [String])] = [
        (["youtube.com"], [
            "ytd-ad-slot-renderer", "ytd-promoted-sparkles-web-renderer", "#masthead-ad",
            "ytd-banner-promo-renderer", ".ytp-ad-overlay-container", "ytd-in-feed-ad-layout-renderer",
            "ytd-display-ad-renderer", "#player-ads", "ytd-statement-banner-renderer",
            "ytd-rich-item-renderer:has(ytd-ad-slot-renderer)", "ytd-merch-shelf-renderer"
        ]),
        (["x.com", "twitter.com"], [
            "div[data-testid=\"cellInnerDiv\"]:has([data-testid=\"placementTracking\"])"
        ])
    ]

    /// Sign-in and the assistants themselves are never touched.
    static let neverBlock: [String] = [
        "chatgpt.com", "openai.com", "claude.ai", "anthropic.com", "gemini.google.com", "grok.com",
        "accounts.google.com", "appleid.apple.com", "login.live.com", "login.microsoftonline.com",
        "web.whatsapp.com", "mail.google.com", "drive.google.com"
    ]
}
