import SwiftUI
import Combine
import WebKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("Match system")
        case .light:  return L("Light")
        case .dark:   return L("Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light:  return NSAppearance(named: .aqua)
        case .dark:   return NSAppearance(named: .darkAqua)
        }
    }
}

/// App state: sidebar selection, appearance, custom locations and idle unloading.
final class ServiceStore: ObservableObject {

    static let shared = ServiceStore()

    @Published var selection: SidebarItem? {
        didSet {
            if case .assistant(let id) = selection {
                UserDefaults.standard.set(id, forKey: "selectedID")
                WebViewPool.shared.touch(id)
            }
            if case .browser(let name) = selection {
                UserDefaults.standard.set(name, forKey: "lastBrowser")
            }
        }
    }

    /// Bumped when assistants are added or removed, or items are dragged into a
    /// new order, so the sidebar and menus redraw.
    @Published var orderRevision = 0

    func moveItems(_ ids: [String], key: String, from offsets: IndexSet, to destination: Int) {
        Ordering.move(ids, key: key, from: offsets, to: destination)
        orderRevision += 1
    }

    /// Moves items of a section that has some items removed from the sidebar.
    /// `visible` is what the sidebar shows; removed items keep their place in `ids`.
    func moveItems(_ ids: [String], visible: [String], key: String, from offsets: IndexSet, to destination: Int) {
        var moved = visible
        moved.move(fromOffsets: offsets, toOffset: destination)
        let shown = Set(visible)
        var next = moved.makeIterator()
        let full = ids.map { shown.contains($0) ? (next.next() ?? $0) : $0 }
        UserDefaults.standard.set(full, forKey: key)
        orderRevision += 1
    }

    // MARK: Assistants added by the user

    func addAssistant(name: String, url: URL) {
        let service = CustomAssistants.add(name: name, url: url)
        orderRevision += 1
        selection = .assistant(service.id)
    }

    func removeAssistant(id: String) {
        WebViewPool.shared.unload(id)
        CustomAssistants.remove(id: id)
        orderRevision += 1
        if activeServiceID == id { selection = .assistant(AIService.builtIn[0].id) }
    }

    // MARK: Drives and sites added by the user

    func addWebApp(name: String, url: URL, kind: CustomWebApps.Kind) {
        let app = CustomWebApps.add(name: name, url: url, kind: kind)
        orderRevision += 1
        selection = kind == .cloud ? .cloud(app.id) : .social(app.id)
    }

    func removeWebApp(id: String) {
        WebViewPool.shared.unload(id)
        CustomWebApps.remove(id: id)
        orderRevision += 1
        if selection == .cloud(id) || selection == .social(id) {
            selection = .assistant(AIService.builtIn[0].id)
        }
    }

    /// Extra folders the user added to Locations.
    @Published var customLocations: [LocationItem] {
        didSet {
            UserDefaults.standard.set(customLocations.map(\.path), forKey: "customLocations")
        }
    }

    /// A short notice shown at the bottom of the window — the result of a send,
    /// which happens after the app has already switched to the assistant.
    @Published var toast: String?
    private var toastTimer: Timer?

    func notify(_ message: String, seconds: TimeInterval = 4) {
        toast = message
        toastTimer?.invalidate()
        toastTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.toast = nil
        }
    }

    // MARK: Browser behaviour (find, zoom, address)

    @Published var showFindBar = false
    @Published var findText = ""
    @Published var findMatched = true
    /// Bumped by ⌘L; the Safari section focuses its address field.
    @Published var addressFocusRequest = 0

    /// The web page on screen right now, whichever section it is in.
    func currentWebView() -> WKWebView? {
        let pool = WebViewPool.shared
        switch selection {
        case .browser(let name):
            let tabs = BrowserTabs.of(BrowserProfile(rawValue: name) ?? .safari)
            return tabs.current.flatMap { pool.existingWebView(for: $0.targetID) }
        case .cloud(let id), .social(let id):
            return pool.existingWebView(for: id)
        default:
            return activeWebView
        }
    }

    func find(backwards: Bool = false) {
        guard let webView = currentWebView(), !findText.isEmpty else { return }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        configuration.caseSensitive = false
        webView.find(findText, configuration: configuration) { [weak self] result in
            self?.findMatched = result.matchFound
        }
    }

    /// nil resets to actual size.
    func zoom(by step: CGFloat?) {
        guard let webView = currentWebView() else { return }
        if let step {
            webView.pageZoom = min(3, max(0.5, webView.pageZoom + step))
        } else {
            webView.pageZoom = 1
        }
    }

    /// Whether the Safari section shows its bookmarks bar.
    @Published var showBookmarksBar: Bool {
        didSet { UserDefaults.standard.set(showBookmarksBar, forKey: "showBookmarksBar") }
    }

    /// How bookmarks are drawn in the bar.
    @Published var bookmarkStyle: BookmarkStyle {
        didSet { UserDefaults.standard.set(bookmarkStyle.rawValue, forKey: "bookmarkStyle") }
    }

    /// Order of the browser toolbar buttons.
    @Published var browserControls: [BrowserControl] {
        didSet { BrowserControl.save(browserControls) }
    }

    /// Order of the sidebar sections, rearranged in Preferences.
    @Published var sectionOrder: [SidebarSection] {
        didSet { SidebarSection.save(sectionOrder) }
    }

    @Published var appearance: AppAppearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "appearance")
            applyAppearance()
        }
    }

    @Published var iconStyle: IconStyle {
        didSet { UserDefaults.standard.set(iconStyle.rawValue, forKey: "iconStyle") }
    }

    @Published var unloadIdleEnabled: Bool {
        didSet { UserDefaults.standard.set(unloadIdleEnabled, forKey: "unloadIdleEnabled") }
    }

    @Published var idleMinutes: Int {
        didSet { UserDefaults.standard.set(idleMinutes, forKey: "idleMinutes") }
    }

    /// Most pages kept loaded at the same time.
    @Published var maxLiveTabs: Int {
        didSet {
            UserDefaults.standard.set(maxLiveTabs, forKey: "maxLiveTabs")
            let keep = activeFillTargetID
            let pool = WebViewPool.shared
            // Apply a lower limit straight away.
            while pool.liveCount > maxLiveTabs,
                  let victim = pool.oldestLoaded(excluding: keep) {
                pool.unload(victim)
            }
        }
    }

    private var timer: Timer?

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "unloadIdleEnabled": true,
            "idleMinutes": 5,
            "maxLiveTabs": 2,
            "appearance": AppAppearance.system.rawValue,
            "iconStyle": IconStyle.adaptive.rawValue
        ])

        let startID = defaults.string(forKey: "selectedID") ?? AIService.all.first?.id ?? "chatgpt"
        selection = .assistant(startID)
        sectionOrder = SidebarSection.load()
        browserControls = BrowserControl.load()
        showBookmarksBar = defaults.bool(forKey: "showBookmarksBar")
        bookmarkStyle = BookmarkStyle(rawValue: defaults.string(forKey: "bookmarkStyle") ?? "") ?? .iconAndName
        customLocations = (defaults.stringArray(forKey: "customLocations") ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { LocationItem(name: ($0 as NSString).lastPathComponent, path: $0, symbol: "folder") }
        unloadIdleEnabled = defaults.bool(forKey: "unloadIdleEnabled")
        idleMinutes = defaults.integer(forKey: "idleMinutes")
        // The picker offers 2, 4, 6 … 12: round an older setting (1, 3) up to the next step.
        let savedLimit = defaults.integer(forKey: "maxLiveTabs")
        let limit = min(12, max(2, savedLimit + savedLimit % 2))
        defaults.set(limit, forKey: "maxLiveTabs")
        maxLiveTabs = limit
        appearance = AppAppearance(rawValue: defaults.string(forKey: "appearance") ?? "system") ?? .system
        iconStyle = IconStyle(rawValue: defaults.string(forKey: "iconStyle") ?? "adaptive") ?? .adaptive

        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            guard let self, self.unloadIdleEnabled else { return }
            WebViewPool.shared.unloadIdle(minutes: self.idleMinutes, activeID: self.activeServiceID)
        }
    }

    // MARK: - Derived state

    /// The assistant currently on screen — directly, or through a pinned chat.
    var activeServiceID: String? {
        switch selection {
        case .assistant(let id): return id
        case .pin(let pinID):    return PinStore.shared.chat(id: pinID)?.serviceID
        default:                 return nil
        }
    }

    var activeService: AIService? { AIService.service(id: activeServiceID) }

    /// The page currently open in the active assistant.
    var activeURL: URL? {
        guard let id = activeServiceID else { return nil }
        return WebViewPool.shared.urls[id] ?? WebViewPool.shared.existingWebView(for: id)?.url
    }

    var activeWebView: WKWebView? {
        guard let id = activeServiceID else { return nil }
        return WebViewPool.shared.existingWebView(for: id)
    }

    var allLocations: [LocationItem] { LocationItem.defaults() + customLocations }

    /// Whichever web tab is on screen — assistants, cloud, social or the browser.
    var activeFillTargetID: String? {
        switch selection {
        case .assistant(let id):      return id
        case .pin(let pinID):         return PinStore.shared.chat(id: pinID)?.serviceID
        case .cloud(let id), .social(let id): return id
        case .browser:                return "browser"
        case .location, .none:        return nil
        }
    }

    // MARK: - Actions

    func select(index: Int) {
        guard AIService.all.indices.contains(index) else { return }
        selection = .assistant(AIService.all[index].id)
    }

    func addLocation() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Add")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if isHidden(url.path, in: .locations) {
            // A removed default folder (Desktop, Home…) comes back in its old place.
            setHidden(false, id: url.path, in: .locations)
            selection = .location(url.path)
            return
        }
        guard !allLocations.contains(where: { $0.path == url.path }) else { return }
        customLocations.append(LocationItem(name: url.lastPathComponent, path: url.path, symbol: "folder"))
        selection = .location(url.path)
    }

    // MARK: Removing items from the sidebar and putting them back

    /// Every item a section can show, in sidebar order, removed ones included.
    func entries(in section: SidebarSection) -> [SidebarEntry] {
        switch section {
        case .assistants:
            return AIService.all.map { SidebarEntry(id: $0.id, name: $0.name) }
        case .pin:
            return []
        case .locations:
            return Ordering.apply(allLocations, key: "filesOrder") { $0.path }
                .map { SidebarEntry(id: $0.path, name: $0.name) }
        case .cloud:
            return Ordering.apply(WebApp.cloud, key: "cloudOrder") { $0.id }
                .map { SidebarEntry(id: $0.id, name: $0.name) }
        case .browser:
            return Ordering.apply(BrowserProfile.allCases, key: "browserOrder") { $0.rawValue }
                .map { SidebarEntry(id: $0.rawValue, name: $0.name) }
        case .social:
            return Ordering.apply(WebApp.social, key: "socialOrder") { $0.id }
                .map { SidebarEntry(id: $0.id, name: $0.name) }
        }
    }

    func hiddenEntries(in section: SidebarSection) -> [SidebarEntry] {
        let hidden = SidebarVisibility.hidden(in: section)
        return entries(in: section).filter { hidden.contains($0.id) }
    }

    func isHidden(_ id: String, in section: SidebarSection) -> Bool {
        SidebarVisibility.hidden(in: section).contains(id)
    }

    func setHidden(_ hide: Bool, id: String, in section: SidebarSection) {
        var hidden = SidebarVisibility.hidden(in: section)
        if hide { hidden.insert(id) } else { hidden.remove(id) }
        SidebarVisibility.setHidden(hidden, in: section)
        orderRevision += 1
        if hide, selectionIs(id, in: section) {
            let firstAssistant = AIService.all.first { !isHidden($0.id, in: .assistants) }
            selection = firstAssistant.map { .assistant($0.id) }
        }
    }

    private func selectionIs(_ id: String, in section: SidebarSection) -> Bool {
        switch (section, selection) {
        case (.assistants, .assistant(let s)): return s == id
        case (.locations, .location(let s)):   return s == id
        case (.cloud, .cloud(let s)):          return s == id
        case (.browser, .browser(let s)):      return s == id
        case (.social, .social(let s)):        return s == id
        default:                               return false
        }
    }

    func removeLocation(path: String) {
        customLocations.removeAll { $0.path == path }
        if selection == .location(path) { selection = .assistant(AIService.builtIn[0].id) }
    }

    /// Pins the chat currently open in the active assistant.
    func pinCurrentChat() {
        guard let service = activeService,
              let webView = WebViewPool.shared.existingWebView(for: service.id),
              let url = webView.url ?? activeURL else { return }
        let title = (webView.title?.isEmpty == false ? webView.title! : service.name)
        PinStore.shared.pin(PinnedChat(serviceID: service.id, title: title, url: url))
    }

    func unpinCurrentChat() {
        guard let url = activeURL else { return }
        PinStore.shared.remove(url: url)
    }

    var currentChatIsPinned: Bool { PinStore.shared.isPinned(url: activeURL) }

    /// Some sites refuse to sign in inside any app. Those can be set to open in
    /// the user's real browser instead of a tab here.
    func opensExternally(_ id: String) -> Bool {
        let key = "openExternally.\(id)"
        if UserDefaults.standard.object(forKey: key) == nil {
            // Google refuses to sign in inside any app's web view, so Gemini starts
            // out pointed at the real browser. The toggle moves it back.
            return id == "gemini"
        }
        return UserDefaults.standard.bool(forKey: key)
    }

    func setOpensExternally(_ value: Bool, for id: String) {
        UserDefaults.standard.set(value, forKey: "openExternally.\(id)")
        if value { WebViewPool.shared.unload(id) }
        objectWillChange.send()
    }

    func moveSections(from offsets: IndexSet, to destination: Int) {
        sectionOrder.move(fromOffsets: offsets, toOffset: destination)
    }

    /// Dropping one section header on another puts it in that section's place.
    func moveSection(_ section: SidebarSection, to target: SidebarSection) {
        guard section != target,
              let from = sectionOrder.firstIndex(of: section),
              let to = sectionOrder.firstIndex(of: target) else { return }
        var order = sectionOrder
        order.remove(at: from)
        order.insert(section, at: to)
        sectionOrder = order
    }

    func moveSection(_ section: SidebarSection, by delta: Int) {
        guard let index = sectionOrder.firstIndex(of: section) else { return }
        let target = index + delta
        guard sectionOrder.indices.contains(target) else { return }
        sectionOrder.swapAt(index, target)
    }

    func moveBrowserControl(_ control: BrowserControl, by delta: Int) {
        guard let index = browserControls.firstIndex(of: control) else { return }
        let target = index + delta
        guard browserControls.indices.contains(target) else { return }
        browserControls.swapAt(index, target)
    }

    /// Dropping one toolbar button on another puts it in that spot.
    func moveBrowserControl(_ control: BrowserControl, onto target: BrowserControl) {
        guard control != target,
              let from = browserControls.firstIndex(of: control),
              let to = browserControls.firstIndex(of: target) else { return }
        browserControls.remove(at: from)
        browserControls.insert(control, at: to)
    }

    func moveBrowserControls(from offsets: IndexSet, to destination: Int) {
        browserControls.move(fromOffsets: offsets, toOffset: destination)
    }

    /// Switches to the assistant and attaches the file itself — its bytes, name
    /// and type — to the chat, as the page's own attach button would.
    func send(file url: URL, to service: AIService, completion: ((String) -> Void)? = nil) {
        let report: (String) -> Void = { [weak self] message in
            completion?(message)
            self?.notify(message)
        }
        if opensExternally(service.id) {
            report(L("%@ is set to open in your browser — drag the file into it there.", service.name))
            return
        }
        let name = url.lastPathComponent

        // A file kept only in iCloud is downloaded before it is sent.
        if !CloudFiles.isLocal(url) {
            report(L("Downloading %@ from iCloud…", name))
            CloudFiles.ensureLocal(url) { [weak self] ok in
                if ok {
                    self?.send(file: url, to: service, completion: completion)
                } else {
                    report(L("%@ couldn't be downloaded from iCloud.", name))
                }
            }
            return
        }

        selection = .assistant(service.id)
        let webView = WebViewPool.shared.webView(for: service.target)
        // Every file goes into a new chat, never into the conversation that was open.
        WebViewPool.shared.load(service.newChatURL, in: service.id)
        AppLog.send("send: \(name) → \(service.name), new chat \(service.newChatURL.absoluteString)")
        notify(L("Opening a new %@ chat for %@…", service.name, name), seconds: 60)

        FileUploader.upload(url, into: webView) { outcome in
            AppLog.send("send result: \(name) → \(service.name): \(outcome)")
            switch outcome {
            case .attached:
                report(L("%@ attached in a new %@ chat.", name, service.name))
            case .probablyAttached:
                report(L("%@ was handed to %@. If you don't see it, drag it into the chat.", name, service.name))
            case .tooLarge:
                report(L("%@ is over 100 MB — too large to attach from here.", name))
            case .unreadable:
                report(L("Couldn't read %@.", name))
            case .noComposer:
                report(L("%@ has no message box open yet. Sign in or open a chat, then send again.", service.name))
            }
        }
    }

    /// Types text — a link, a quote — into the assistant's message box, unsent.
    func send(text: String, to service: AIService) {
        if opensExternally(service.id) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            notify(L("%@ opens in your browser — the text is on the clipboard, paste it there.", service.name))
            NSWorkspace.shared.open(service.url)
            return
        }
        selection = .assistant(service.id)
        let webView = WebViewPool.shared.webView(for: service.target)
        WebViewPool.shared.load(service.newChatURL, in: service.id)
        notify(L("Opening a new %@ chat…", service.name), seconds: 60)
        FileUploader.insertText(text, into: webView) { [weak self] ok in
            self?.notify(ok ? L("Added to the %@ message box — edit it and send.", service.name)
                            : L("%@ has no message box open yet. Sign in or open a chat, then try again.", service.name))
        }
    }

    func applyAppearance() {
        let appearance = self.appearance.nsAppearance
        DispatchQueue.main.async { NSApp.appearance = appearance }
    }
}
