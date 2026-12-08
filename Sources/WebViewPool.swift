import AppKit
import WebKit

/// Creates web views lazily, keeps them alive while in use and throws them away
/// when they have been idle, so inactive tabs stop costing memory.
final class WebViewPool: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, WKDownloadDelegate {

    static let shared = WebViewPool()

    @Published private(set) var loadedIDs: Set<String> = []
    /// Error text for targets whose page failed to load, keyed by target id.
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var loadingIDs: Set<String> = []
    /// Current page URL per target, so the UI can show it and test pins.
    @Published private(set) var urls: [String: URL] = [:]
    @Published private(set) var titles: [String: String] = [:]
    @Published private(set) var progress: [String: Double] = [:]
    /// The site's own name — "YouTube", "Google" — for the Browser's title.
    @Published private(set) var siteNames: [String: String] = [:]
    private var progressObservers: [String: NSKeyValueObservation] = [:]
    /// The most recent file each tab downloaded, ready to send to an assistant.
    @Published private(set) var lastDownload: [String: URL] = [:]
    /// A file shown over a Social tab's page, inside the app — a PDF someone sent.
    @Published var inlinePreview: [String: URL] = [:]

    /// Shows a file: inside the tab for Social, elsewhere in a viewer or Quick Look.
    func present(_ file: URL, from targetID: String?) {
        if let targetID, WebApp.social.contains(where: { $0.id == targetID }) {
            AppLog.quickLook("inline: \(file.path) in \(targetID)")
            inlinePreview[targetID] = file
        } else {
            FilePreview.show(file)
        }
    }
    /// The last few downloads of each tab, newest first.
    @Published private(set) var recentDownloads: [String: [URL]] = [:]
    private var downloadFolders: [ObjectIdentifier: URL] = [:]
    private var downloadCompletions: [ObjectIdentifier: (URL?) -> Void] = [:]

    private var downloads: [ObjectIdentifier: (download: WKDownload, targetID: String, destination: URL?)] = [:]

    private var views: [String: WKWebView] = [:]
    private var lastUsed: [String: Date] = [:]
    private var targetByView: [ObjectIdentifier: WebTarget] = [:]
    private var popupWindows: [ObjectIdentifier: NSWindow] = [:]

    private let processPool = WKProcessPool()
    private var pressureSource: DispatchSourceMemoryPressure?

    override init() {
        super.init()
        WebCryptoKey.prepare()
        watchMemoryPressure()
    }

    // MARK: - Memory

    /// How many pages may stay loaded at once. Opening one more drops the one
    /// you used longest ago — its process exits and its memory goes back.
    var liveLimit: Int {
        max(1, UserDefaults.standard.integer(forKey: "maxLiveTabs"))
    }

    /// Tabs that stay running in the background no matter what — WhatsApp by
    /// default, so messages keep arriving while you use the rest of the app.
    /// They don't count towards the page limit and are never unloaded for it.
    var keepAlive: Set<String> {
        let saved = UserDefaults.standard.stringArray(forKey: "keepAlive") ?? ["whatsapp"]
        return Set(saved)
    }

    func setKeepAlive(_ on: Bool, for id: String) {
        var set = keepAlive
        if on { set.insert(id) } else { set.remove(id) }
        UserDefaults.standard.set(Array(set), forKey: "keepAlive")
        objectWillChange.send()
    }

    /// Loads the always-on tabs in the background right after launch.
    func startKeepAliveTabs() {
        for app in WebApp.social + WebApp.cloud where keepAlive.contains(app.id) {
            _ = webView(for: app.target)
        }
    }

    /// Tabs that, once opened, keep running in the background until you unload
    /// them yourself: every assistant and Apple Music, plus the always-on tabs.
    /// The page limit, the idle timer and memory pressure never unload them,
    /// and leaving them doesn't pause what they are playing.
    static let staysOpenOnceLoaded: Set<String> = ["applemusic"]

    func staysAlive(_ id: String) -> Bool {
        keepAlive.contains(id)
            || WebViewPool.staysOpenOnceLoaded.contains(id)
            || AIService.all.contains { $0.id == id }
    }

    private var unloadableCount: Int {
        views.keys.filter { !staysAlive($0) }.count
    }

    private func enforceLiveLimit(keeping id: String) {
        guard unloadableCount > liveLimit else { return }
        let oldestFirst = lastUsed
            .filter { $0.key != id && !staysAlive($0.key) }
            .sorted { $0.value < $1.value }
            .map(\.key)
        for candidate in oldestFirst where unloadableCount > liveLimit {
            unload(candidate)
        }
    }

    /// When macOS reports memory pressure, keep only the page in front
    /// (and the tabs that stay alive in the background).
    private func watchMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical],
                                                             queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let newest = self.lastUsed.max { $0.value < $1.value }?.key
            for id in self.views.keys where id != newest && !self.staysAlive(id) {
                self.unload(id)
            }
        }
        source.resume()
        pressureSource = source
    }

    // MARK: - User agent per target

    func uaPreset(for target: WebTarget) -> UAPreset {
        if let raw = UserDefaults.standard.string(forKey: "ua.\(target.id)"),
           let preset = UAPreset(rawValue: raw) {
            return preset
        }
        return target.defaultUA
    }

    func setUAPreset(_ preset: UAPreset, for target: WebTarget) {
        UserDefaults.standard.set(preset.rawValue, forKey: "ua.\(target.id)")
        unload(target.id)
    }

    // MARK: - Configuration

    private func makeConfiguration(ua: UAPreset, targetID: String = "") -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.processPool = processPool              // one shared web process family
        config.websiteDataStore = .default()         // persistent cookies -> stay logged in
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.applicationNameForUserAgent = "Version/18.3 Safari/605.1.15"

        var source = """
        try { Object.defineProperty(navigator, 'webdriver', { get: () => false }); } catch (e) {}
        """

        // When the tab claims to be Chrome, give it the globals a real Chrome has.
        // Sign-in pages compare the user agent against these; a mismatch is exactly
        // what marks a page as running inside an app.
        if ua == .chrome || ua == .chromeWindows {
            let platform = ua == .chromeWindows ? "Windows" : "macOS"
            let arch = ua == .chromeWindows ? "x86" : "arm"
            source += """

            try {
              if (!window.chrome) {
                window.chrome = { runtime: {}, csi: function () {}, loadTimes: function () {} };
              }
              if (!navigator.userAgentData) {
                const brands = [
                  { brand: 'Chromium', version: '131' },
                  { brand: 'Google Chrome', version: '131' },
                  { brand: 'Not_A Brand', version: '24' }
                ];
                const data = {
                  brands: brands,
                  mobile: false,
                  platform: '\(platform)',
                  getHighEntropyValues: function () {
                    return Promise.resolve({
                      brands: brands, mobile: false, platform: '\(platform)',
                      platformVersion: '15.0.0', architecture: '\(arch)', bitness: '64',
                      model: '', uaFullVersion: '131.0.6778.86', fullVersionList: brands
                    });
                  },
                  toJSON: function () { return { brands: brands, mobile: false, platform: '\(platform)' }; }
                };
                Object.defineProperty(navigator, 'userAgentData', { get: () => data });
              }
            } catch (e) {}
            """
        }

        config.userContentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        config.userContentController.addUserScript(
            WKUserScript(source: MediaGrabber.contextRecorder,
                         injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        if targetID == "whatsapp" {
            WhatsAppExtras.install(into: config.userContentController)
        }
        if targetID == "instagram" || targetID == "x" {
            config.userContentController.addUserScript(
                WKUserScript(source: SocialVideo.captureScript, injectionTime: .atDocumentStart,
                             forMainFrameOnly: true))
        }
        let blocker = AdBlocker.shared
        if blocker.enabled {
            for list in blocker.ruleLists { config.userContentController.add(list) }
            config.userContentController.addUserScript(
                WKUserScript(source: AdBlocker.youTubeScript, injectionTime: .atDocumentEnd,
                             forMainFrameOnly: true))
            config.userContentController.addUserScript(
                WKUserScript(source: AdBlocker.hideRecorder, injectionTime: .atDocumentStart,
                             forMainFrameOnly: true))
            if blocker.rejectCookies, !AIService.all.contains(where: { $0.id == targetID }) {
                config.userContentController.addUserScript(
                    WKUserScript(source: AdBlocker.cookieScript, injectionTime: .atDocumentEnd,
                                 forMainFrameOnly: false))
            }
        }
        return config
    }

    // MARK: - Access

    func webView(for target: WebTarget) -> WKWebView {
        if let existing = views[target.id] {
            touch(target.id)
            targetByView[ObjectIdentifier(existing)] = target
            return existing
        }

        let view = IMaxWebView(frame: .zero,
                               configuration: makeConfiguration(ua: uaPreset(for: target), targetID: target.id))
        view.sendsMediaToAI = true   // Send to AI in every tab: assistants, clouds, browser, social.
        view.mediaEverywhere = target.mediaEverywhere
        view.customUserAgent = uaPreset(for: target).value
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        view.navigationDelegate = self
        view.uiDelegate = self
        if #available(macOS 13.3, *) { view.isInspectable = true }

        views[target.id] = view
        targetByView[ObjectIdentifier(view)] = target
        let progressID = target.id
        progressObservers[progressID] = view.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            let value = view.estimatedProgress
            DispatchQueue.main.async { self?.progress[progressID] = value }
        }
        load(target.url, in: target.id)
        touch(target.id)
        publishLoaded()

        let id = target.id
        DispatchQueue.main.async { [weak self] in self?.enforceLiveLimit(keeping: id) }
        return view
    }

    func existingWebView(for id: String) -> WKWebView? { views[id] }

    /// Puts the ad blocker's current rules into every open tab; pages pick
    /// them up from their next load.
    func applyContentRules() {
        let lists = AdBlocker.shared.ruleLists
        for view in views.values {
            let controller = view.configuration.userContentController
            controller.removeAllContentRuleLists()
            for list in lists { controller.add(list) }
        }
    }

    func isLoaded(_ id: String) -> Bool { views[id] != nil }

    func touch(_ id: String) { lastUsed[id] = Date() }

    func load(_ url: URL, in id: String) {
        guard let view = views[id] else { return }
        clearFailure(id)
        var request = URLRequest(url: url)
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        view.load(request)
    }

    /// Full retry: drop the web view (and its process) and start over.
    func retry(_ target: WebTarget) {
        unload(target.id)
        _ = webView(for: target)
    }

    func signIn(_ target: WebTarget) {
        guard let url = target.signInURL else { return retry(target) }
        _ = webView(for: target)
        load(url, in: target.id)
    }

    // MARK: - Unloading

    /// Drops a target's web view; its web content process exits and the RAM goes back.
    func unload(_ id: String) {
        guard let view = views.removeValue(forKey: id) else { return }
        progressObservers.removeValue(forKey: id)?.invalidate()
        view.stopLoading()
        view.loadHTMLString("", baseURL: nil)
        view.navigationDelegate = nil
        view.uiDelegate = nil
        if view.superview != nil { view.removeFromSuperview() }
        targetByView.removeValue(forKey: ObjectIdentifier(view))
        lastUsed.removeValue(forKey: id)
        clearFailure(id)
        DispatchQueue.main.async {
            self.loadingIDs.remove(id)
            self.urls.removeValue(forKey: id)
            self.titles.removeValue(forKey: id)
        }
        publishLoaded()
    }

    /// Loaded pages right now — read synchronously, unlike `loadedIDs`.
    var liveCount: Int { unloadableCount }

    func oldestLoaded(excluding id: String?) -> String? {
        lastUsed.filter { $0.key != id && views[$0.key] != nil && !staysAlive($0.key) }
            .min { $0.value < $1.value }?.key
    }

    func unloadAll(except keepID: String?) {
        for id in views.keys where id != keepID && !keepAlive.contains(id) { unload(id) }
    }

    /// Called on a timer: unload anything untouched for `minutes`, never the active one.
    func unloadIdle(minutes: Int, activeID: String?) {
        guard minutes > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(minutes) * 60)
        for (id, stamp) in lastUsed where id != activeID && stamp < cutoff && !staysAlive(id) {
            unload(id)
        }
    }

    private func publishLoaded() {
        let ids = Set(views.keys)
        DispatchQueue.main.async { self.loadedIDs = ids }
    }

    private func clearFailure(_ id: String) {
        DispatchQueue.main.async { self.failures.removeValue(forKey: id) }
    }

    private func setFailure(_ message: String, for webView: WKWebView) {
        guard let target = targetByView[ObjectIdentifier(webView)] else { return }
        DispatchQueue.main.async {
            self.failures[target.id] = message
            self.loadingIDs.remove(target.id)
        }
    }

    // MARK: - Data

    func clearData(for target: WebTarget, completion: @escaping () -> Void) {
        unload(target.id)
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            let matching = records.filter { record in
                target.allowedHosts.contains { record.displayName.contains($0) }
            }
            store.removeData(ofTypes: types, for: matching) {
                DispatchQueue.main.async { completion() }
            }
        }
    }

    func clearAllData(completion: @escaping () -> Void) {
        unloadAll(except: nil)
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast
        ) { DispatchQueue.main.async { completion() } }
    }

    // MARK: - Navigation policy

    private func staysInApp(_ url: URL, target: WebTarget?) -> Bool {
        guard let target else { return true }
        if target.keepAllLinks { return true }
        guard let host = url.host?.lowercased() else { return true }
        let allowed = target.allowedHosts + AIService.authHosts
        return allowed.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow); return
        }
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download); return
        }
        let scheme = url.scheme?.lowercased() ?? ""

        if !["http", "https", "about", "blob", "data"].contains(scheme) {
            NSWorkspace.shared.open(url)      // mailto:, itms-apps:, custom schemes
            decisionHandler(.cancel); return
        }

        let target = targetByView[ObjectIdentifier(webView)]

        // A Social or Cloud page opening one of its own files (a PDF someone sent)
        // would replace the chat. Show the file in Quick Look instead.
        if (scheme == "blob" || scheme == "data"), navigationAction.targetFrame?.isMainFrame ?? true,
           target?.keepAllLinks ?? false, !(target?.id.hasPrefix("browser") ?? false) {
            AppLog.send("navigation: \(url.absoluteString.prefix(120)) — fetching for Quick Look")
            openInQuickLook(url, from: webView)
            decisionHandler(.cancel); return
        }

        // ⌘-click in the Safari section opens a background tab, as in Safari.
        if navigationAction.navigationType == .linkActivated,
           navigationAction.modifierFlags.contains(.command),
           target?.id.hasPrefix("browser") ?? false {
            BrowserTabs.open(url, select: false, from: target?.id)
            decisionHandler(.cancel); return
        }
        // Addresses carrying utm_, fbclid, gclid… load without them.
        if navigationAction.targetFrame?.isMainFrame ?? false,
           navigationAction.request.httpMethod?.uppercased() ?? "GET" == "GET",
           let clean = AdBlocker.shared.cleaned(url) {
            decisionHandler(.cancel)
            webView.load(URLRequest(url: clean))
            return
        }
        // Links that leave an assistant open in the Safari section.
        if navigationAction.navigationType == .linkActivated, !staysInApp(url, target: target) {
            BrowserTabs.open(url)
            decisionHandler(.cancel); return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if !navigationResponse.canShowMIMEType || disposition.hasPrefix("attachment") {
            decisionHandler(.download)
            return
        }
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode >= 400 {
            setFailure(L("The page answered with HTTP %lld.", http.statusCode), for: webView)
        }
        decisionHandler(.allow)
    }

    /// Fetches a page's own file (blob:/data:) and opens it in Quick Look.
    private func openInQuickLook(_ url: URL, from webView: WKWebView) {
        MediaGrabber.fetchInPage(webView, src: url.absoluteString, kind: "file", name: "",
                                 folder: PageSharing.folder) { file in
            DispatchQueue.main.async {
                if let file {
                    let id = self.targetByView[ObjectIdentifier(webView)]?.id
                    if let id { self.recordDownload(file, for: id) }
                    self.present(file, from: id)
                } else {
                    ServiceStore.shared.notify(L("Couldn't open that file. Use the chat's download button instead."))
                }
            }
        }
    }

    // MARK: - Downloads (Google Drive, OneDrive, Dropbox, MEGA, any page)

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        track(download, from: webView)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        track(download, from: webView)
    }

    private func track(_ download: WKDownload, from webView: WKWebView) {
        let id = targetByView[ObjectIdentifier(webView)]?.id ?? "browser"
        AppLog.send("download started in \(id): \(download.originalRequest?.url?.absoluteString.prefix(120) ?? "?")")
        download.delegate = self
        downloads[ObjectIdentifier(download)] = (download, id, nil)
    }

    /// Downloads `url` with the tab's own session (cookies, sign-in). `folder`
    /// nil means Downloads; otherwise the file goes there quietly.
    func download(_ url: URL, in webView: WKWebView, to folder: URL? = nil,
                  completion: ((URL?) -> Void)? = nil) {
        webView.startDownload(using: URLRequest(url: url)) { [weak self] download in
            guard let self else { return }
            let key = ObjectIdentifier(download)
            download.delegate = self
            self.downloads[key] = (download, self.targetByView[ObjectIdentifier(webView)]?.id ?? "browser", nil)
            if let folder { self.downloadFolders[key] = folder }
            if let completion { self.downloadCompletions[key] = completion }
        }
    }

    /// Saves into Downloads, as Safari does, never overwriting a file.
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let quiet = downloadFolders[ObjectIdentifier(download)]
        let folder = quiet ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let base = (suggestedFilename as NSString).deletingPathExtension
        let ext = (suggestedFilename as NSString).pathExtension
        var destination = folder.appendingPathComponent(suggestedFilename)
        var index = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)")
            index += 1
        }
        downloads[ObjectIdentifier(download)]?.destination = destination
        if quiet == nil {
            DispatchQueue.main.async {
                ServiceStore.shared.notify(L("Downloading %@…", destination.lastPathComponent), seconds: 60)
            }
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        let quiet = downloadFolders.removeValue(forKey: key) != nil
        let completion = downloadCompletions.removeValue(forKey: key)
        guard let entry = downloads.removeValue(forKey: key), let saved = entry.destination else {
            AppLog.send("download finished with no file")
            completion?(nil)
            return
        }
        let file = FileTypes.ensureExtension(saved)
        AppLog.send("download finished: \(file.path)")
        DispatchQueue.main.async {
            completion?(file)
            guard !quiet else { return }
            self.recordDownload(file, for: entry.targetID)
            ServiceStore.shared.notify(L("Downloaded %@.", file.lastPathComponent), seconds: 4)
            // In Social, a document or photo someone sent opens for viewing.
            if WebApp.social.contains(where: { $0.id == entry.targetID }) {
                self.present(file, from: entry.targetID)
            }
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let key = ObjectIdentifier(download)
        downloads.removeValue(forKey: key)
        downloadFolders.removeValue(forKey: key)
        let completion = downloadCompletions.removeValue(forKey: key)
        AppLog.send("download failed: \(error.localizedDescription)")
        DispatchQueue.main.async {
            completion?(nil)
            ServiceStore.shared.notify(L("Download failed: %@", error.localizedDescription))
        }
    }

    /// Cloud tabs: the assistant the next downloaded file goes to, by tab.
    @Published var sendNextDownload: [String: String] = [:]

    /// Remembers a file saved to Downloads, for the bar and the paper-plane menu.
    func recordDownload(_ file: URL, for targetID: String) {
        if let serviceID = sendNextDownload.removeValue(forKey: targetID),
           let service = AIService.service(id: serviceID) {
            DispatchQueue.main.async { ServiceStore.shared.send(file: file, to: service) }
        }
        lastDownload[targetID] = file
        var list = recentDownloads[targetID] ?? []
        list.removeAll { $0 == file }
        list.insert(file, at: 0)
        recentDownloads[targetID] = Array(list.prefix(5))
    }

    func targetID(of webView: WKWebView) -> String? {
        targetByView[ObjectIdentifier(webView)]?.id
    }

    // MARK: - Load state

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard let target = targetByView[ObjectIdentifier(webView)] else { return }
        DispatchQueue.main.async { self.loadingIDs.insert(target.id) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard let target = targetByView[ObjectIdentifier(webView)] else { return }
        let url = webView.url
        DispatchQueue.main.async { self.urls[target.id] = url }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let target = targetByView[ObjectIdentifier(webView)] else { return }
        let url = webView.url
        let title = webView.title
        DispatchQueue.main.async {
            self.loadingIDs.remove(target.id)
            self.failures.removeValue(forKey: target.id)
            self.urls[target.id] = url
            self.titles[target.id] = title
        }
        // Sites name themselves in og:site_name / application-name; otherwise
        // the name comes from the address.
        let script = """
        (function () {
          var m = document.querySelector('meta[property="og:site_name"]')
               || document.querySelector('meta[name="application-name"]')
               || document.querySelector('meta[name="apple-mobile-web-app-title"]');
          return m ? m.content : null;
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            let declared = (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = (!declared.isEmpty && declared.count <= 30) ? declared : SiteName.from(url)
            DispatchQueue.main.async { self?.siteNames[target.id] = name }
        }
        if let link = url?.absoluteString,
           link.contains("signin/rejected") || link.contains("deniedsigninrejected")
            || link.contains("disallowed_useragent") {
            DispatchQueue.main.async {
                self.failures[target.id] = """
                Google refused the sign-in, saying this browser may not be secure.                 It does that when it thinks a page is running inside an app rather                 than a real browser. Switching the browser identity below is what                 usually gets past it — Firefox works most often.
                """
            }
        }

        if AutoFill.automatic {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.autoFillIfSignIn(webView, target: target)
            }
        }
    }

    // MARK: - Passwords

    /// Types the saved user name and password into the page's sign-in form,
    /// after Touch ID when that is switched on.
    func fillCredentials(in id: String, completion: ((Bool) -> Void)? = nil) {
        guard let view = views[id], KeychainStore.has(id: id) else {
            completion?(false); return
        }
        KeychainStore.authenticate(reason: L("fill your saved password")) { approved in
            guard approved, let item = KeychainStore.read(id: id) else {
                completion?(false); return
            }
            view.evaluateJavaScript(AutoFill.fillScript(user: item.account,
                                                        password: item.password))
            completion?(true)
        }
    }

    private func autoFillIfSignIn(_ webView: WKWebView, target: WebTarget) {
        guard KeychainStore.has(id: target.id) else { return }
        webView.evaluateJavaScript(AutoFill.hasSignInFormScript) { [weak self] result, _ in
            guard let self, (result as? Bool) == true else { return }
            self.fillCredentials(in: target.id)
        }
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        report(error, webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error, webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        setFailure(L("The web process stopped. Reload to continue."), for: webView)
    }

    private func report(_ error: Error, _ webView: WKWebView) {
        let ns = error as NSError
        // -999 is a cancelled load, which happens on every redirect-driven sign-in.
        guard ns.code != NSURLErrorCancelled else { return }
        setFailure(ns.localizedDescription, for: webView)
    }

    // MARK: - Popups (needed by Google / Apple / OpenAI sign-in)

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {

        if let url = navigationAction.request.url, navigationAction.targetFrame == nil,
           url.absoluteString != "about:blank", !url.absoluteString.isEmpty {
            let target = targetByView[ObjectIdentifier(webView)]
            let scheme = url.scheme?.lowercased() ?? ""

            // A file opened in a new window — a PDF in WhatsApp, a photo —
            // exists only inside this page: save it and show it in Quick Look.
            if scheme == "blob" || scheme == "data" {
                AppLog.send("new window: \(url.absoluteString.prefix(120)) — fetching for Quick Look")
                openInQuickLook(url, from: webView)
                return nil
            }

            // The Safari section opens new windows as new tabs.
            if target?.id.hasPrefix("browser") ?? true {
                BrowserTabs.open(url, from: target?.id)
                return nil
            }

            // Inside the same site (switching Google accounts, signing in):
            // stay in the tab. Anywhere else: a new tab in the Safari section.
            if staysInApp(url, target: target) && !(target?.keepAllLinks ?? false) {
                webView.load(navigationAction.request)
            } else if let host = url.host, let own = target?.allowedHosts,
                      own.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                webView.load(navigationAction.request)
            } else {
                BrowserTabs.open(url)
            }
            return nil
        }

        // No URL yet means the page intends to write into the window itself —
        // that is the shape of a real sign-in pop-up, so give it one.
        let popup = WKWebView(frame: NSRect(x: 0, y: 0, width: 520, height: 680),
                              configuration: configuration)
        if let target = targetByView[ObjectIdentifier(webView)] {
            popup.customUserAgent = uaPreset(for: target).value
            targetByView[ObjectIdentifier(popup)] = target
        }
        popup.navigationDelegate = self
        popup.uiDelegate = self

        let window = NSWindow(contentRect: popup.frame,
                              styleMask: [.titled, .closable, .resizable],
                              backing: .buffered,
                              defer: false)
        // Programmatic NSWindows release themselves on close; we also hold a strong
        // reference here, which would over-release and crash the app the moment a
        // sign-in pop-up was dismissed.
        window.isReleasedWhenClosed = false
        window.title = L("Sign in")
        window.contentView = popup
        window.center()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        popupWindows[ObjectIdentifier(popup)] = window

        return popup
    }

    func webViewDidClose(_ webView: WKWebView) {
        let key = ObjectIdentifier(webView)
        if let window = popupWindows.removeValue(forKey: key) {
            window.delegate = nil
            window.contentView = nil
            window.close()
        }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        targetByView.removeValue(forKey: key)
    }

    /// The user closed a sign-in pop-up with the red button.
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let popup = window.contentView as? WKWebView else { return }
        let key = ObjectIdentifier(popup)
        popup.stopLoading()
        popup.navigationDelegate = nil
        popup.uiDelegate = nil
        window.delegate = nil
        popupWindows.removeValue(forKey: key)
        targetByView.removeValue(forKey: key)
    }

    // MARK: - JS dialogs

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("OK"))
        alert.addButton(withTitle: L("Cancel"))
        completionHandler(alert.runModal() == .alertFirstButtonReturn)
    }

    // MARK: - File picker (uploading files to the sites)

    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.begin { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }
}


/// A site's everyday name from its address: www.youtube.com → "YouTube".
enum SiteName {
    private static let known: [String: String] = [
        "youtube": "YouTube", "google": "Google", "github": "GitHub", "linkedin": "LinkedIn",
        "whatsapp": "WhatsApp", "chatgpt": "ChatGPT", "openai": "OpenAI", "facebook": "Facebook",
        "instagram": "Instagram", "x": "X", "twitter": "X", "tiktok": "TikTok", "reddit": "Reddit",
        "wikipedia": "Wikipedia", "netflix": "Netflix", "amazon": "Amazon", "apple": "Apple",
        "icloud": "iCloud", "microsoft": "Microsoft", "live": "Microsoft", "office": "Microsoft 365",
        "dropbox": "Dropbox", "mega": "MEGA", "claude": "Claude", "anthropic": "Anthropic",
        "grok": "Grok", "gmail": "Gmail", "mercadolivre": "Mercado Livre", "uol": "UOL",
        "globo": "Globo", "pinterest": "Pinterest", "spotify": "Spotify", "twitch": "Twitch"
    ]

    static func from(_ url: URL?) -> String {
        guard let host = url?.host?.lowercased() else { return "" }
        var labels = host.split(separator: ".").map(String.init)
        if labels.first == "www" || labels.first == "m" { labels.removeFirst() }
        guard labels.count >= 2 else { return labels.first.map(capitalize) ?? host }
        // example.com.br / example.co.uk → "example"
        var index = labels.count - 2
        if labels.count >= 3, labels.last!.count == 2, ["com", "co", "org", "net", "gov", "edu", "ac"].contains(labels[index]) {
            index -= 1
        }
        // Google's own services keep their name: mail.google.com → "Gmail" is rare; use "Google"
        let core = labels[index]
        return known[core] ?? capitalize(core)
    }

    private static func capitalize(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst()
    }
}
