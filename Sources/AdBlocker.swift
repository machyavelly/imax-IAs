import Foundation
import WebKit

/// Blocks ads and trackers in every web tab, the way AdGuard does in Safari:
/// WebKit content rules stop the requests before they leave the Mac, hide the
/// empty ad frames left behind, and a small script skips YouTube video ads.
/// On top of the built-in rules it can use EasyList, EasyPrivacy and AdGuard
/// lists (checked daily), the user's own blocked sites and hidden elements.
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

    /// Sites the user blocks completely, on top of the lists.
    @Published private(set) var blocked: [String] {
        didSet { UserDefaults.standard.set(blocked, forKey: "adBlockBlocked") }
    }

    /// "Hide This Element": CSS selectors per site.
    @Published private(set) var hidden: [String: [String]] {
        didSet { UserDefaults.standard.set(hidden, forKey: "adBlockHidden") }
    }

    @Published private(set) var lists: Set<FilterList> {
        didSet { UserDefaults.standard.set(lists.map(\.rawValue), forKey: "adBlockLists") }
    }

    /// Hide cookie banners and press their "Reject" button.
    @Published var rejectCookies: Bool {
        didSet {
            UserDefaults.standard.set(rejectCookies, forKey: "adBlockRejectCookies")
            if rejectCookies, !FilterStore.has(.cookieNotices) { updateLists() } else { rebuild() }
        }
    }

    /// Take utm_, fbclid, gclid and the like out of the addresses you open.
    @Published var stripTracking: Bool {
        didSet { UserDefaults.standard.set(stripTracking, forKey: "adBlockStripTracking") }
    }

    @Published private(set) var ruleLists: [WKContentRuleList] = []
    @Published private(set) var ruleCount = 0
    @Published private(set) var status = ""
    @Published private(set) var updating = false
    private var generation = 0

    private init() {
        let defaults = UserDefaults.standard
        enabled = defaults.object(forKey: "adBlockEnabled") as? Bool ?? true
        allowed = defaults.stringArray(forKey: "adBlockAllowed") ?? []
        blocked = defaults.stringArray(forKey: "adBlockBlocked") ?? []
        hidden = defaults.dictionary(forKey: "adBlockHidden") as? [String: [String]] ?? [:]
        let savedLists = defaults.stringArray(forKey: "adBlockLists")?.compactMap(FilterList.init(rawValue:))
        lists = Set(savedLists ?? [.easyList, .easyPrivacy])
        rejectCookies = defaults.object(forKey: "adBlockRejectCookies") as? Bool ?? true
        stripTracking = defaults.object(forKey: "adBlockStripTracking") as? Bool ?? true
        rebuild()
        // Fresh lists on the first launch of each day, a little after launch so it never slows startup.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, self.enabled, FilterStore.needsUpdate(self.activeLists) else { return }
            self.updateLists()
        }
    }

    /// The lists in use: the chosen ones, plus cookie notices when that's on.
    var activeLists: Set<FilterList> {
        var set = lists.subtracting([.cookieNotices])
        if rejectCookies { set.insert(.cookieNotices) }
        return set
    }

    // MARK: Lists

    func setList(_ list: FilterList, on: Bool) {
        if on { lists.insert(list) } else { lists.remove(list) }
        if on && !FilterStore.has(list) { updateLists() } else { rebuild() }
    }

    func updateLists() {
        guard !updating else { return }
        updating = true
        status = L("Downloading lists…")
        FilterStore.update(Array(activeLists)) { [weak self] failed in
            guard let self else { return }
            self.updating = false
            self.status = failed.isEmpty ? "" : L("Couldn't download %@.", failed.map(\.title).joined(separator: ", "))
            self.rebuild()
        }
    }

    // MARK: Allow and block lists

    static func host(from text: String) -> String? {
        var host = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let url = URL(string: host.contains("://") ? host : "https://" + host), let h = url.host { host = h }
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        return AdFilterParser.isASCIIHost(host) ? host : nil
    }

    func allow(_ text: String) {
        guard let host = Self.host(from: text), !allowed.contains(host) else { return }
        allowed.append(host)
        allowed.sort()
        rebuild()
    }

    func disallow(_ host: String) {
        allowed.removeAll { $0 == host }
        rebuild()
    }

    func block(_ text: String) {
        guard let host = Self.host(from: text), !blocked.contains(host) else { return }
        blocked.append(host)
        blocked.sort()
        rebuild()
    }

    func unblock(_ host: String) {
        blocked.removeAll { $0 == host }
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

    // MARK: Hide This Element

    func hide(_ selector: String, on host: String) {
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var list = hidden[site] ?? []
        guard !list.contains(selector) else { return }
        list.append(selector)
        hidden[site] = list
        rebuildUserRules()
    }

    func showAgain(on host: String) {
        hidden.removeValue(forKey: host)
        rebuildUserRules()
    }

    // MARK: Rules

    private func rebuild() {
        generation += 1
        let current = generation
        guard enabled else {
            ruleLists = []
            ruleCount = 0
            DispatchQueue.main.async { WebViewPool.shared.applyContentRules() }
            return
        }
        let builtInBlocks = makeBuiltInBlocks()
        let active = activeLists
        let essentials = AdBlockLists.neverBlock + allowed
        let customBlocked = blocked
        let hiddenNow = hidden
        if !updating { status = L("Preparing rules…") }
        DispatchQueue.global(qos: .userInitiated).async {
            let filters = FilterList.allCases.filter(active.contains).compactMap(FilterStore.load)
            let main = RuleBuilder.mainRules(builtInBlocks: builtInBlocks,
                                             builtInGeneric: AdBlockLists.cosmetic,
                                             builtInSite: AdBlockLists.siteCosmetic,
                                             filters: filters,
                                             customBlocked: customBlocked,
                                             essentials: essentials)
            let user = RuleBuilder.userRules(hiddenNow)
            Self.compile(main, prefix: "imax-adblock-") { mainList in
                Self.compile(user, prefix: "imax-hidden-") { userList in
                    guard current == self.generation else { return }
                    self.ruleLists = [mainList, userList].compactMap { $0 }
                    self.ruleCount = mainList == nil ? 0 : main.count + user.count
                    if !self.updating { self.status = mainList == nil ? L("The rules couldn't be prepared.") : "" }
                    WebViewPool.shared.applyContentRules()
                }
            }
        }
    }

    /// Only the hidden-elements list changed: keep the big one as it is.
    private func rebuildUserRules() {
        guard enabled else { return }
        let user = RuleBuilder.userRules(hidden)
        Self.compile(user, prefix: "imax-hidden-") { [weak self] userList in
            guard let self else { return }
            var lists = self.ruleLists.filter { !($0.identifier.hasPrefix("imax-hidden-")) }
            if let userList { lists.append(userList) }
            self.ruleLists = lists
            WebViewPool.shared.applyContentRules()
        }
    }

    /// Compiled lists are kept by WebKit; an unchanged list is reused, not
    /// compiled again, so launching stays instant.
    private static func compile(_ rules: [[String: Any]], prefix: String,
                                completion: @escaping (WKContentRuleList?) -> Void) {
        guard !rules.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let identifier = prefix + RuleBuilder.fingerprint(data)
        DispatchQueue.main.async {
            let store = WKContentRuleListStore.default()!
            store.lookUpContentRuleList(forIdentifier: identifier) { existing, _ in
                if let existing { completion(existing); return }
                store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                    if let error { AppLog.append("ad blocker: \(error.localizedDescription)\n") }
                    completion(list)
                    guard list != nil else { return }
                    // Drop the older versions of this list.
                    store.getAvailableContentRuleListIdentifiers { ids in
                        for old in ids ?? [] where (old.hasPrefix(prefix) && old != identifier) || old == "imax-adblock" {
                            store.removeContentRuleList(forIdentifier: old) { _ in }
                        }
                    }
                }
            }
        }
    }

    private func makeBuiltInBlocks() -> [[String: Any]] {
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
        return rules
    }

    // MARK: Tracking in links

    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "twclid", "ttclid",
        "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "vero_id", "rb_clickid", "s_cid", "ml_subscriber", "ml_subscriber_hash", "spm", "scm"
    ]

    /// The address without tracking parameters, or nil when it has none.
    func cleaned(_ url: URL) -> URL? {
        guard enabled, stripTracking,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems, !items.isEmpty,
              let host = url.host?.lowercased(),
              !AdBlockLists.neverBlock.contains(where: { host == $0 || host.hasSuffix("." + $0) }),
              !isAllowed(url) else { return nil }
        let kept = items.filter { item in
            let name = item.name.lowercased()
            return !(name.hasPrefix("utm_") || Self.trackingParameters.contains(name))
        }
        guard kept.count != items.count else { return nil }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.url
    }

    /// Presses "Reject all" on the common cookie banners (OneTrust, Cookiebot,
    /// Didomi, Quantcast, Google, Usercentrics…), then gives the page its
    /// scrolling back. Runs for the first 15 seconds of each page.
    static let cookieScript = """
    (function () {
      if (window.__imaxCookies) { return; }
      window.__imaxCookies = true;
      var selectors = [
        '#onetrust-reject-all-handler', '.ot-pc-refuse-all-handler',
        '#CybotCookiebotDialogBodyButtonDecline', '#CybotCookiebotDialogBodyLevelButtonLevelOptinDeclineAll',
        '#didomi-notice-disagree-button', '.didomi-continue-without-agreeing',
        '.qc-cmp2-summary-buttons button[mode="secondary"]', 'button.sp_choice_type_REJECT_ALL',
        '[data-testid="uc-deny-all-button"]', '#truste-consent-required', '.truste-consent-required',
        '.cmpboxbtnno', '.cc-deny', '.cky-btn-reject', '#cookie_action_close_header_reject',
        '.osano-cm-denyAll', '[data-cookiefirst-action="reject"]', '.iubenda-cs-reject-btn',
        '#axeptio_btn_dismiss', '.fc-cta-do-not-consent', 'button[data-cookiebanner="accept_only_essential_button"]',
        'form[action*="consent.google"] button[aria-label^="Reject"]', 'form[action*="consent.youtube"] button[aria-label^="Reject"]'
      ];
      var words = /^(reject all|reject|decline|decline all|refuse|refuse all|deny|deny all|only necessary|necessary only|use necessary cookies only|rejeitar|rejeitar tudo|recusar|recusar tudo|apenas necess[aá]rios|alle ablehnen|ablehnen|tout refuser|refuser|continuer sans accepter|rifiuta|rifiuta tutto|rechazar|rechazar todo)$/i;
      var banner = /(cookie|consent|gdpr|cmp|privacy|truste|onetrust|didomi)/i;
      function visible(el) { var r = el.getBoundingClientRect(); return r.width > 0 && r.height > 0; }
      function tryReject() {
        for (var i = 0; i < selectors.length; i++) {
          var el = document.querySelector(selectors[i]);
          if (el && visible(el)) { el.click(); return true; }
        }
        var buttons = document.querySelectorAll('button, a[role="button"], [role="button"]');
        for (var j = 0; j < buttons.length; j++) {
          var b = buttons[j];
          var text = (b.innerText || '').trim();
          if (text.length > 40 || !words.test(text) || !visible(b)) { continue; }
          for (var p = b, depth = 0; p && depth < 8; p = p.parentElement, depth++) {
            if (banner.test((p.id || '') + ' ' + (p.className && p.className.baseVal === undefined ? p.className : ''))) {
              b.click(); return true;
            }
          }
        }
        return false;
      }
      var tries = 0;
      var timer = setInterval(function () {
        tries++;
        if (tryReject() || tries > 30) {
          clearInterval(timer);
          ['html', 'body'].forEach(function (tag) {
            var el = document.querySelector(tag);
            if (el && getComputedStyle(el).overflow === 'hidden') { el.style.setProperty('overflow', 'auto', 'important'); }
          });
        }
      }, 500);
    })();
    """

    /// Remembers what was right-clicked, for "Hide This Element".
    static let hideRecorder = """
    window.addEventListener('contextmenu', function (e) { window.__imaxHideTarget = e.target; }, true);
    """

    /// Hides the right-clicked element at once and returns a selector for it:
    /// the largest wrapper of the same size, by id when it has a stable one.
    static let hideScript = """
    (function () {
      var el = window.__imaxHideTarget;
      if (!el || el.nodeType !== 1) { return null; }
      var box = el.getBoundingClientRect();
      while (el.parentElement && el.parentElement !== document.body && el.parentElement !== document.documentElement) {
        var p = el.parentElement.getBoundingClientRect();
        if (Math.abs(p.width - box.width) <= 6 && Math.abs(p.height - box.height) <= 6) { el = el.parentElement; } else { break; }
      }
      function stable(name) { return /^[A-Za-z][A-Za-z0-9_-]*$/.test(name) && !/[0-9]{3,}/.test(name); }
      var parts = [];
      var node = el;
      while (node && node.nodeType === 1 && node !== document.body && node !== document.documentElement && parts.length < 7) {
        if (node.id && stable(node.id)) { parts.unshift('#' + CSS.escape(node.id)); break; }
        var part = node.tagName.toLowerCase();
        var classes = Array.prototype.filter.call(node.classList, stable).slice(0, 2);
        if (classes.length) { part += '.' + classes.map(function (c) { return CSS.escape(c); }).join('.'); }
        var parent = node.parentElement;
        if (parent) {
          var same = Array.prototype.filter.call(parent.children, function (c) { return c.tagName === node.tagName; });
          if (same.length > 1) { part += ':nth-of-type(' + (same.indexOf(node) + 1) + ')'; }
        }
        parts.unshift(part);
        node = parent;
      }
      if (node === document.body) { parts.unshift('body'); }
      var selector = parts.join(' > ');
      try {
        document.querySelectorAll(selector).forEach(function (n) { n.style.setProperty('display', 'none', 'important'); });
      } catch (e) { return null; }
      return selector;
    })();
    """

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
