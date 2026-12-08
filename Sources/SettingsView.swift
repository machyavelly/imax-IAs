import SwiftUI
import AppKit

struct SettingsView: View {
    @ObservedObject private var store = ServiceStore.shared
    @ObservedObject private var pool = WebViewPool.shared
    @ObservedObject private var pins = PinStore.shared
    @AppStorage("fileViewMode") private var fileViewMode = FileViewMode.list.rawValue
    @AppStorage("cacheLimitMB") private var cacheLimitMB = 1024
    @ObservedObject private var cache = CacheManager.shared
    @ObservedObject private var loginItem = LoginItem.shared
    @ObservedObject private var adBlocker = AdBlocker.shared
    @State private var newAllowedSite = ""
    @State private var newBlockedSite = ""
    @AppStorage("calculateFolderSizes") private var calculateFolderSizes = true
    @State private var ghostRevision = 0
    @State private var message = ""

    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            backgroundTab.tabItem { Label("Background", systemImage: "square.stack.3d.down.right") }
            whatsAppTab.tabItem { Label("WhatsApp", systemImage: "message") }
            sidebarTab.tabItem { Label("Sidebar", systemImage: "sidebar.left") }
            filesTab.tabItem { Label("Files", systemImage: "folder") }
            browserTab.tabItem { Label("Browser", systemImage: "safari") }
            adBlockTab.tabItem { Label("Ad Blocker", systemImage: "hand.raised") }
            PasswordsView().tabItem { Label("Passwords", systemImage: "key") }
            sessions.tabItem { Label("Sessions", systemImage: "person.crop.circle") }
        }
        .frame(width: 680, height: 560)
    }

    // MARK: - General

    private var general: some View {
        Form {
            Section("Startup") {
                Toggle("Open iMax IA when you log in", isOn: $loginItem.enabled)
                if loginItem.needsApproval {
                    HStack {
                        Text("macOS is waiting for your approval in Login Items.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items…") { LoginItem.openSettings() }
                    }
                }
            }

            Section("Appearance") {
                Picker("Theme", selection: $store.appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                Picker("Sidebar icons", selection: $store.iconStyle) {
                    ForEach(IconStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 14) {
                    ForEach(AIService.all) { service in
                        ServiceIcon(service: service, size: 22)
                    }
                    Spacer()
                }
            }

            Section("Cache") {
                Picker("Cache limit", selection: $cacheLimitMB) {
                    Text("500 MB").tag(512)
                    Text("1 GB").tag(1024)
                    Text("2 GB").tag(2048)
                }
                .onChange(of: cacheLimitMB) { CacheManager.shared.setLimit(megabytes: $0) }

                HStack {
                    Text("Cache now: \(ByteCountFormatter.string(fromByteCount: cache.cacheBytes, countStyle: .file))")
                    Spacer()
                    Button("Clear Cache Now") { cache.trim(everything: true) }
                }
                Text("Kept under the limit automatically, emptying what you used least first. Signed-in site data (\(ByteCountFormatter.string(fromByteCount: cache.siteDataBytes, countStyle: .file)), including WhatsApp's) is never touched, so you stay signed in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onAppear { cache.check() }

            Section("Memory") {
                Picker("Pages kept loaded", selection: $store.maxLiveTabs) {
                    Text("2").tag(2)
                    Text("4").tag(4)
                    Text("6").tag(6)
                    Text("8").tag(8)
                    Text("10").tag(10)
                    Text("12").tag(12)
                }
                Text("Each open site is its own WebKit process. Opening one more than this drops the one you used longest ago; it reloads, still signed in, when you come back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Assistants and Music aren't counted: once opened, they keep running in the background, still playing, until you unload them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle("Unload tabs after they sit idle", isOn: $store.unloadIdleEnabled)
                Picker("Idle time", selection: $store.idleMinutes) {
                    Text("2 minutes").tag(2)
                    Text("5 minutes").tag(5)
                    Text("10 minutes").tag(10)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                }
                .disabled(!store.unloadIdleEnabled)

                HStack {
                    Text("Loaded now: \(pool.loadedIDs.count)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Unload all but current") {
                        pool.unloadAll(except: store.activeServiceID)
                    }
                }
            }

            Section {
                DisclosureGroup("Compatibility") {
                    compatibilityRows
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Background

    private var backgroundTab: some View {
        Form {
            Section("Background") {
                ForEach(WebApp.social) { app in
                    Toggle("Keep \(app.name) running in the background", isOn: Binding(
                        get: { pool.keepAlive.contains(app.id) },
                        set: { pool.setKeepAlive($0, for: app.id) }
                    ))
                }
                Text("Always-on tabs load when the app opens and are never unloaded, so new messages keep arriving while you use other sections. They don't count towards the page limit.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

        }
        .formStyle(.grouped)
    }

    // MARK: - WhatsApp

    private var whatsAppTab: some View {
        Form {
            Section("WhatsApp") {
                Toggle("Keep deleted and edited messages", isOn: Binding(
                    get: { WhatsAppExtras.keepsDeleted },
                    set: {
                        UserDefaults.standard.set($0, forKey: "whatsappKeepDeleted")
                        WhatsAppExtras.setGhost(.saveStatus, WhatsAppExtras.Ghost.saveStatus.isOn)
                    }
                ))
                ForEach(WhatsAppExtras.Ghost.allCases) { option in
                    Toggle(option.title, isOn: Binding(
                        get: { option.isOn },
                        set: { WhatsAppExtras.setGhost(option, $0); ghostRevision += 1 }
                    ))
                }
                .id(ghostRevision)
                Text("Ghost mode: what you turn on here applies at once to the open WhatsApp tab. Hiding blue ticks also keeps chats marked unread until you reply.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Every message that arrives while iMax IA is open is saved on this Mac, with its photos, videos, voice notes and documents. When someone deletes or edits one, the original text shows up again under it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Show Archive") { WhatsAppArchive.shared.showInFinder() }
                }
            }

        }
        .formStyle(.grouped)
    }

    // MARK: - Ad Blocker

    private var adBlockTab: some View {
        Form {
            Section {
                Toggle("Block ads and trackers", isOn: $adBlocker.enabled)
            } footer: {
                Text("Works in every web tab — Safari, Chrome, Clouds and Social: ad and tracker requests are stopped before they leave your Mac, empty ad spaces are hidden, and YouTube video ads are skipped. Sign-in pages and the assistants are never affected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Group {
                Section {
                    ForEach(FilterList.allCases.filter { $0 != .cookieNotices }) { list in
                        Toggle(isOn: Binding(get: { adBlocker.lists.contains(list) },
                                             set: { adBlocker.setList(list, on: $0) })) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(list.title)
                                Text(list.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack {
                        if adBlocker.updating { ProgressView().controlSize(.small) }
                        Text(listStatus).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Update Now") { adBlocker.updateLists() }
                            .disabled(adBlocker.updating)
                    }
                } header: {
                    Text("Filter lists")
                } footer: {
                    Text("Downloaded from their makers and checked for updates the first time you open the app each day.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Extras") {
                    Toggle("Hide cookie notices and reject them", isOn: $adBlocker.rejectCookies)
                    Toggle("Remove tracking from links (utm, fbclid, gclid…)", isOn: $adBlocker.stripTracking)
                }

                Section {
                    if adBlocker.hidden.isEmpty {
                        Text("Right-click anything on a page and choose Hide This Element.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(adBlocker.hidden.keys.sorted(), id: \.self) { host in
                        HStack {
                            Text(host)
                            Text(L("%lld hidden", adBlocker.hidden[host]?.count ?? 0))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Show Again") { adBlocker.showAgain(on: host) }
                        }
                    }
                } header: {
                    Text("Hidden elements")
                }

                Section("Blocked sites") {
                    if adBlocker.blocked.isEmpty {
                        Text("No sites of your own.").foregroundStyle(.secondary)
                    }
                    ForEach(adBlocker.blocked, id: \.self) { host in
                        HStack {
                            Text(host)
                            Spacer()
                            Button { adBlocker.unblock(host) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help("Remove")
                        }
                    }
                    HStack {
                        TextField("Site", text: $newBlockedSite, prompt: Text("ads.example.com"))
                            .onSubmit(addBlockedSite)
                        Button("Block", action: addBlockedSite)
                            .disabled(newBlockedSite.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Section("Allowed sites") {
                    if adBlocker.allowed.isEmpty {
                        Text("No sites — ads are blocked everywhere.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(adBlocker.allowed, id: \.self) { host in
                        HStack {
                            Text(host)
                            Spacer()
                            Button { adBlocker.disallow(host) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                                .help("Remove")
                        }
                    }
                    HStack {
                        TextField("Site", text: $newAllowedSite, prompt: Text("example.com"))
                            .onSubmit(addAllowedSite)
                        Button("Add", action: addAllowedSite)
                            .disabled(newAllowedSite.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .disabled(!adBlocker.enabled)
        }
        .formStyle(.grouped)
    }

    private var listStatus: String {
        if !adBlocker.status.isEmpty { return adBlocker.status }
        let rules = L("%lld rules", adBlocker.ruleCount)
        guard let date = FilterStore.lastUpdate else { return rules }
        return rules + " · " + L("Updated %@", date.formatted(date: .abbreviated, time: .shortened))
    }

    private func addBlockedSite() {
        adBlocker.block(newBlockedSite)
        newBlockedSite = ""
    }

    private func addAllowedSite() {
        adBlocker.allow(newAllowedSite)
        newAllowedSite = ""
    }

    // MARK: - Files

    private var filesTab: some View {
        Form {
            Section {
                Picker("Default view", selection: $fileViewMode) {
                    ForEach(FileViewMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Toggle("Calculate folder sizes", isOn: $calculateFolderSizes)
            } footer: {
                Text("In the list view, each folder shows how much it holds, worked out in the background. Right-click a file for tags, ZIP and image conversion; ⌘T opens a new tab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Sidebar

    private var sidebarTab: some View {
        Form {
            Section {
                ForEach(Array(store.sectionOrder.enumerated()), id: \.element.id) { index, section in
                    HStack {
                        Label(section.title, systemImage: section.symbol)
                        Spacer()
                        ControlGroup {
                            Button { store.moveSection(section, by: -1) } label: {
                                Image(systemName: "chevron.up")
                            }
                            .disabled(index == 0)
                            .help("Move Up")
                            Button { store.moveSection(section, by: 1) } label: {
                                Image(systemName: "chevron.down")
                            }
                            .disabled(index == store.sectionOrder.count - 1)
                            .help("Move Down")
                        }
                        .controlSize(.small)
                        .fixedSize()
                    }
                }
            } header: {
                Text("Sections")
            } footer: {
                Text("To reorder the items inside a section, drag them in the sidebar, as in the Finder. Drag a section title onto another to move the section.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(store.sectionOrder.filter { $0 != .pin }) { section in
                Section {
                    ForEach(store.entries(in: section)) { entry in
                        Toggle(entry.name, isOn: Binding(
                            get: { !store.isHidden(entry.id, in: section) },
                            set: { store.setHidden(!$0, id: entry.id, in: section) }
                        ))
                    }
                } header: {
                    Label(section.title, systemImage: section.symbol)
                } footer: {
                    if section == store.sectionOrder.filter({ $0 != .pin }).last {
                        Text("Uncheck an item to remove it from the sidebar, and check it to put it back. You can also right-click an item, or a section title, in the sidebar.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restore Default Order") { store.sectionOrder = SidebarSection.defaultOrder }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Browser

    private var browserTab: some View {
        Form {
            Section("Toolbar") {
                Text("The Browser buttons sit in the window's toolbar. To rearrange them, hold ⌘ and drag a button to a new spot, or right-click the toolbar and choose Customize Toolbar… to move, add or remove buttons.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section("Bookmarks") {
                HStack {
                    Text("Safari favorites")
                    Spacer()
                    Button("Allow Full Disk Access…") { SafariFavorites.openFullDiskAccessSettings() }
                }
                Text("Clicking the address field shows your favorites, including those of Safari on this Mac. Reading Safari's favorites needs iMax IA turned on in System Settings › Privacy & Security › Full Disk Access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Home page")
                    Spacer()
                    Text(BrowserTab.home.absoluteString)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Compatibility

    /// Shown as a sub-section of General.
    @ViewBuilder
    private var compatibilityRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Browser identity").font(.headline).padding(.top, 6)
                ForEach(AIService.all) { service in
                    Picker(service.name, selection: Binding(
                        get: { pool.uaPreset(for: service.target) },
                        set: { pool.setUAPreset($0, for: service.target) }
                    )) {
                        ForEach(UAPreset.allCases) { Text($0.title).tag($0) }
                    }
                }
                Text("What each assistant reports as its browser. Firefox gets past Google's app check most often; the others work with Safari.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

            Text("Open outside the app").font(.headline).padding(.top, 8)
                ForEach(AIService.all) { service in
                    Toggle(service.name, isOn: Binding(
                        get: { store.opensExternally(service.id) },
                        set: { store.setOpensExternally($0, for: service.id) }
                    ))
                }
                Text("Sites that refuse to sign in inside any app open in your default browser instead, where passkeys and the Passwords app work.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Sessions

    private var sessions: some View {
        Form {
            Section("Pinned chats") {
                HStack {
                    Text(pins.pins.isEmpty ? L("Nothing pinned yet — open a chat and press ⌘D.")
                                           : L("%lld pinned", pins.pins.count))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([pins.folder])
                    }
                }
            }

            Section("Sign-ins") {
                ForEach(AIService.all) { service in
                    HStack {
                        Text(service.name)
                        Spacer()
                        Button("Clear data") {
                            pool.clearData(for: service.target) {
                                message = L("%@ data cleared.", service.name)
                            }
                        }
                    }
                }
                ForEach(WebApp.cloud + WebApp.social) { app in
                    HStack {
                        Text(app.name)
                        Spacer()
                        Button("Clear data") {
                            pool.clearData(for: app.target) {
                                message = L("%@ data cleared.", app.name)
                            }
                        }
                    }
                }
                Button("Clear data for everything") {
                    pool.clearAllData { message = L("All data cleared.") }
                }
                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}
