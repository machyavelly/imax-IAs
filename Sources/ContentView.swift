import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}

    /// A page that leaves the screen stops any audio or video it was playing —
    /// except the tabs that stay alive in the background (assistants, Apple
    /// Music, WhatsApp), which keep playing while you use the rest of the app.
    /// Off-screen pages are also throttled by WebKit itself.
    static func dismantleNSView(_ nsView: WKWebView, coordinator: ()) {
        let pool = WebViewPool.shared
        if let id = pool.targetID(of: nsView), pool.staysAlive(id) { return }
        nsView.pauseAllMediaPlayback(completionHandler: nil)
    }
}

/// Sidebar icon: the bundled mark for the service, in the style chosen in
/// Preferences — light/dark following the system, or full color.
struct ServiceIcon: View {
    let service: AIService
    var size: CGFloat = 18

    @ObservedObject private var store = ServiceStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if service.isCustom {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.8))
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color(nsColor: .secondaryLabelColor))
            } else if let image = ServiceIcons.image(id: service.id,
                                              style: store.iconStyle,
                                              dark: colorScheme == .dark,
                                              points: size, scale: displayScale) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Text(service.badge)
                    .font(.system(size: size * 0.72, weight: .semibold, design: .rounded))
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color(nsColor: .secondaryLabelColor))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Icon for a browser in the sidebar: the Safari or Chrome mark when bundled, otherwise a symbol.
struct BrowserIcon: View {
    let profile: BrowserProfile
    var size: CGFloat = 18

    @ObservedObject private var store = ServiceStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let image = ServiceIcons.image(id: profile.rawValue, style: store.iconStyle,
                                              dark: colorScheme == .dark,
                                              points: size, scale: displayScale) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: profile.symbol)
                    .font(.system(size: size * 0.78))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Icon for a cloud or social tab: a bundled PNG when one exists, otherwise a symbol.
struct WebAppIcon: View {
    let app: WebApp
    var size: CGFloat = 18

    @ObservedObject private var store = ServiceStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let image = ServiceIcons.image(id: app.id, style: store.iconStyle,
                                              dark: colorScheme == .dark,
                                              points: size, scale: displayScale) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else if app.id == "x" {
                Text("\u{1D54F}")        // the letter X, not the brand mark
                    .font(.system(size: size * 0.86, weight: .semibold))
            } else {
                Image(systemName: app.symbol)
                    .font(.system(size: size * 0.78))
            }
        }
        .frame(width: size, height: size)
    }
}

struct ContentView: View {
    @ObservedObject private var store = ServiceStore.shared
    @ObservedObject private var pool = WebViewPool.shared
    @ObservedObject private var pins = PinStore.shared

    @State private var openedPin: UUID?
    @State private var renaming: PinnedChat?
    @State private var renameText = ""
    @State private var dropTarget: String?
    @State private var sectionDropTarget: SidebarSection?
    @State private var adding: AddKind?

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
                .overlay(alignment: .bottom) {
                    if let toast = store.toast {
                        Text(toast)
                            .font(.callout)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.regularMaterial, in: Capsule())
                            .shadow(radius: 4, y: 2)
                            .padding(.bottom, 18)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.easeOut(duration: 0.2), value: store.toast)
        }
        .frame(minWidth: 940, minHeight: 620)
        .onChange(of: store.selection) { _ in openSelectedPin() }
        .onAppear { openSelectedPin() }
        .sheet(item: $renaming) { chat in renameSheet(chat) }
        .sheet(item: $adding) { AddAssistantSheet(kind: $0) }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $store.selection) {
            ForEach(store.sectionOrder) { section in
                Section {
                    sectionBody(section)
                } header: {
                    sectionHeader(section)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 290)
    }

    /// Section title: right-click to move it or put back removed items; drag it
    /// onto another title to swap places, as in the Finder.
    private func sectionHeader(_ section: SidebarSection) -> some View {
        Text(section.title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .top) {
                if sectionDropTarget == section {
                    Rectangle().fill(Color.accentColor).frame(height: 2).offset(y: -3)
                }
            }
            .onDrag {
                NSItemProvider(object: ("imax-section:" + section.rawValue) as NSString)
            }
            .onDrop(of: [UTType.plainText], isTargeted: Binding(
                get: { sectionDropTarget == section },
                set: { sectionDropTarget = $0 ? section : (sectionDropTarget == section ? nil : sectionDropTarget) }
            )) { providers in
                guard let provider = providers.first else { return false }
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? String, text.hasPrefix("imax-section:"),
                          let dragged = SidebarSection(rawValue: String(text.dropFirst("imax-section:".count)))
                    else { return }
                    DispatchQueue.main.async { store.moveSection(dragged, to: section) }
                }
                return true
            }
            .contextMenu {
                Button("Move Section Up") { store.moveSection(section, by: -1) }
                    .disabled(store.sectionOrder.first == section)
                Button("Move Section Down") { store.moveSection(section, by: 1) }
                    .disabled(store.sectionOrder.last == section)
                let hidden = store.hiddenEntries(in: section)
                if !hidden.isEmpty {
                    Divider()
                    Menu("Show in Sidebar") {
                        ForEach(hidden) { entry in
                            Button(entry.name) { store.setHidden(false, id: entry.id, in: section) }
                        }
                        Divider()
                        Button("Show All") {
                            for entry in hidden { store.setHidden(false, id: entry.id, in: section) }
                        }
                    }
                }
            }
    }

    /// "Add IA", "Add Drive" and "Add.." at the end of their sections.
    private func addButton(_ kind: AddKind) -> some View {
        Button {
            adding = kind
        } label: {
            Label(kind.buttonTitle, systemImage: "plus")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
    }

    private func removeFromSidebarButton(_ id: String, in section: SidebarSection) -> some View {
        Button("Remove from Sidebar") { store.setHidden(true, id: id, in: section) }
    }

    @ViewBuilder
    private func sectionBody(_ section: SidebarSection) -> some View {
        switch section {
        case .assistants:
            let all = AIService.all
            let hidden = SidebarVisibility.hidden(in: .assistants)
            let services = all.filter { !hidden.contains($0.id) }
            ForEach(services) { service in
                assistantRow(service).tag(SidebarItem.assistant(service.id))
            }
            .onMove { store.moveItems(all.map(\.id), visible: services.map(\.id), key: "assistantOrder", from: $0, to: $1) }
            addButton(.assistant)

        case .pin:
            if pins.pins.isEmpty {
                Text("Pin a chat with ⌘D")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(pins.pins) { chat in
                    pinRow(chat).tag(SidebarItem.pin(chat.id))
                }
                .onMove { pins.move(from: $0, to: $1) }
            }

        case .locations:
            let allLocations = Ordering.apply(store.allLocations, key: "filesOrder") { $0.path }
            let hidden = SidebarVisibility.hidden(in: .locations)
            let locations = allLocations.filter { !hidden.contains($0.path) }
            ForEach(locations) { location in
                Label(location.name, systemImage: location.symbol)
                    .tag(SidebarItem.location(location.path))
                    .contextMenu {
                        if location.path != RecentFiles.path {
                            Button("Reveal in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([location.url])
                            }
                        }
                        if store.customLocations.contains(where: { $0.path == location.path }) {
                            Button("Remove from Files") {
                                store.removeLocation(path: location.path)
                            }
                        } else {
                            removeFromSidebarButton(location.path, in: .locations)
                        }
                    }
            }
            .onMove { store.moveItems(allLocations.map(\.path), visible: locations.map(\.path), key: "filesOrder", from: $0, to: $1) }
            Button {
                store.addLocation()
            } label: {
                Label("Add Folder…", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

        case .cloud:
            let all = Ordering.apply(WebApp.cloud, key: "cloudOrder") { $0.id }
            let hidden = SidebarVisibility.hidden(in: .cloud)
            let apps = all.filter { !hidden.contains($0.id) }
            ForEach(apps) { app in
                webAppRow(app, in: .cloud).tag(SidebarItem.cloud(app.id))
            }
            .onMove { store.moveItems(all.map(\.id), visible: apps.map(\.id), key: "cloudOrder", from: $0, to: $1) }
            addButton(.cloud)

        case .browser:
            let all = Ordering.apply(BrowserProfile.allCases, key: "browserOrder") { $0.rawValue }
            let hidden = SidebarVisibility.hidden(in: .browser)
            let browsers = all.filter { !hidden.contains($0.rawValue) }
            ForEach(browsers) { profile in
                browserRow(profile).tag(SidebarItem.browser(profile.rawValue))
            }
            .onMove { store.moveItems(all.map(\.rawValue), visible: browsers.map(\.rawValue), key: "browserOrder", from: $0, to: $1) }

        case .social:
            let all = Ordering.apply(WebApp.social, key: "socialOrder") { $0.id }
            let hidden = SidebarVisibility.hidden(in: .social)
            let apps = all.filter { !hidden.contains($0.id) }
            ForEach(apps) { app in
                webAppRow(app, in: .social).tag(SidebarItem.social(app.id))
            }
            .onMove { store.moveItems(all.map(\.id), visible: apps.map(\.id), key: "socialOrder", from: $0, to: $1) }
            addButton(.social)
        }
    }

    private func browserRow(_ profile: BrowserProfile) -> some View {
        HStack(spacing: 10) {
            BrowserIcon(profile: profile)
            Text(profile.name)
            Spacer()
            if pool.loadedIDs.contains(where: { BrowserProfile.of(targetID: $0) == profile }) {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 6, height: 6)
            }
        }
        .padding(.vertical, 2)
        .contextMenu { removeFromSidebarButton(profile.rawValue, in: .browser) }
    }

    private func webAppRow(_ app: WebApp, in section: SidebarSection) -> some View {
        HStack(spacing: 10) {
            WebAppIcon(app: app)
            Text(app.name)
            Spacer()
            if pool.loadingIDs.contains(app.id) {
                ProgressView().controlSize(.small).scaleEffect(0.6)
            } else if pool.loadedIDs.contains(app.id) {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 6, height: 6)
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Reload") { pool.retry(app.target) }
            if pool.loadedIDs.contains(app.id) {
                Button("Unload \(app.name)") { pool.unload(app.id) }
            }
            if app.id == "whatsapp" {
                Divider()
                Button("Show WhatsApp Archive") { WhatsAppArchive.shared.showInFinder() }
            }
            Divider()
            removeFromSidebarButton(app.id, in: section)
            if app.isCustom {
                Button("Remove \(app.name)") { store.removeWebApp(id: app.id) }
            }
        }
    }

    private func assistantRow(_ service: AIService) -> some View {
        HStack(spacing: 10) {
            ServiceIcon(service: service)
            Text(service.name)
            Spacer()
            if pool.loadingIDs.contains(service.id) {
                ProgressView().controlSize(.small).scaleEffect(0.6)
            } else if pool.failures[service.id] != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.caption)
            } else if pool.loadedIDs.contains(service.id) {
                Circle()
                    .fill(service.tint)
                    .frame(width: 6, height: 6)
            }
        }
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .stroke(dropTarget == service.id ? Color.accentColor : .clear, lineWidth: 2)
        )
        .onDrop(of: [UTType.fileURL], isTargeted: Binding(
            get: { dropTarget == service.id },
            set: { dropTarget = $0 ? service.id : nil }
        )) { providers in
            receive(providers, for: service)
        }
        .contextMenu {
            Button("Reload") { pool.retry(service.target) }
            if pool.loadedIDs.contains(service.id) {
                Button("Unload \(service.name)") { pool.unload(service.id) }
            }
            Divider()
            removeFromSidebarButton(service.id, in: .assistants)
            if service.isCustom {
                Button("Remove \(service.name)") { store.removeAssistant(id: service.id) }
            }
        }
    }

    /// Dropping a file on an assistant hands it straight to that assistant.
    private func receive(_ providers: [NSItemProvider], for service: AIService) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url, !url.hasDirectoryPath else { return }
            DispatchQueue.main.async { store.send(file: url, to: service) }
        }
        return true
    }

    private func pinRow(_ chat: PinnedChat) -> some View {
        HStack(spacing: 10) {
            if let service = chat.service {
                ServiceIcon(service: service, size: 15)
            } else {
                Image(systemName: "pin")
            }
            Text(chat.title)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.vertical, 2)
        .help(chat.url.absoluteString)
        .contextMenu {
            Button("Rename…") {
                renameText = chat.title
                renaming = chat
            }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(chat.url.absoluteString, forType: .string)
            }
            Divider()
            Button("Unpin") { pins.remove(id: chat.id) }
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        switch store.selection {
        case .assistant, .pin:
            if let service = store.activeService {
                assistantDetail(service)
            } else {
                placeholder
            }

        case .location(let path):
            // One Files view for every place: replacing it would empty the toolbar.
            let isRecents = path == RecentFiles.path
            FileBrowserView(title: isRecents ? L("Recents") : (path as NSString).lastPathComponent,
                            start: isRecents ? FileManager.default.homeDirectoryForCurrentUser
                                             : URL(fileURLWithPath: path),
                            recents: isRecents)

        case .cloud(let id), .social(let id):
            if let app = WebApp.find(id) {
                WebAppView(app: app)
            } else {
                placeholder
            }

        case .browser(let name):
            BrowserView(tabs: BrowserTabs.of(BrowserProfile(rawValue: name) ?? .safari))
                .id(name)

        case .none:
            placeholder
        }
    }

    private var placeholder: some View {
        Text("Pick something in the sidebar.")
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func assistantDetail(_ service: AIService) -> some View {
        if store.opensExternally(service.id) {
            ExternalTabView(service: service)
                .navigationTitle(service.name)
        } else {
            webDetail(service)
        }
    }

    private func webDetail(_ service: AIService) -> some View {
        ZStack {
            WebViewContainer(webView: pool.webView(for: service.target))
                .id(service.id)
            if let message = pool.failures[service.id] {
                LoadFailureView(service: service, message: message)
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(service.name)
        .toolbar { toolbar(service) }
        .labelStyle(.iconOnly)
    }

    @ToolbarContentBuilder
    private func toolbar(_ service: AIService) -> some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { pool.existingWebView(for: service.id)?.goBack() } label: {
                Label("Back", systemImage: "chevron.left").labelStyle(.iconOnly)
            }
            .help("Back")

            Button { pool.existingWebView(for: service.id)?.goForward() } label: {
                Label("Forward", systemImage: "chevron.right").labelStyle(.iconOnly)
            }
            .help("Forward")
        }

        ToolbarItemGroup {
            Button {
                if store.currentChatIsPinned { store.unpinCurrentChat() } else { store.pinCurrentChat() }
            } label: {
                Label(store.currentChatIsPinned ? L("Unpin Chat") : L("Pin Chat"),
                      systemImage: store.currentChatIsPinned ? "pin.fill" : "pin")
                .labelStyle(.iconOnly)
            }
            .help(store.currentChatIsPinned ? L("Unpin this chat") : L("Pin this chat"))

            Button { pool.existingWebView(for: service.id)?.reloadFromOrigin() } label: {
                Label("Reload", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
            }
            .help("Reload")

            SendToAIMenu(targetID: service.id)
                .labelStyle(.iconOnly)
        }
    }

    // MARK: - Pins

    private func openSelectedPin() {
        guard case .pin(let id) = store.selection, let chat = pins.chat(id: id),
              let service = chat.service else { return }
        guard openedPin != id else { return }
        openedPin = id
        _ = pool.webView(for: service.target)
        pool.load(chat.url, in: service.id)
    }

    private func renameSheet(_ chat: PinnedChat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename pinned chat")
                .font(.headline)
            TextField("Title", text: $renameText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
            HStack {
                Spacer()
                Button("Cancel") { renaming = nil }
                Button("Save") {
                    let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { pins.rename(id: chat.id, to: trimmed) }
                    renaming = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

/// Shown over the web area when an assistant refuses to load.
struct LoadFailureView: View {
    let service: AIService
    let message: String
    @ObservedObject private var pool = WebViewPool.shared

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)

            Text("\(service.name) didn't load")
                .font(.title3.weight(.semibold))

            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 10) {
                Button("Reload") { pool.retry(service.target) }
                    .keyboardShortcut(.defaultAction)
                if service.signInURL != nil {
                    Button("Open sign-in page") { pool.signIn(service.target) }
                }
                Button("Open in browser") { NSWorkspace.shared.open(service.url) }
            }

            Button("Always open \(service.name) in my browser") {
                ServiceStore.shared.setOpensExternally(true, for: service.id)
            }
            .buttonStyle(.link)

            Picker("User agent", selection: Binding(
                get: { pool.uaPreset(for: service.target) },
                set: { pool.setUAPreset($0, for: service.target) }
            )) {
                ForEach(UAPreset.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 340)

            Text("Some sign-in pages only accept one of these strings. Switching reloads the assistant.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
        }
        .padding(34)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(40)
    }
}


/// Shown instead of a web view when an assistant is set to open in the real browser.
struct ExternalTabView: View {
    let service: AIService
    @ObservedObject private var store = ServiceStore.shared

    var body: some View {
        VStack(spacing: 14) {
            ServiceIcon(service: service, size: 44)

            Text("\(service.name) opens in your browser")
                .font(.title3.weight(.semibold))

            Text("This assistant is set to open outside iMax IA. Use it when a site refuses to sign in inside an app — passkeys and the Passwords app only work in a real browser.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button("Open \(service.name)") { NSWorkspace.shared.open(service.url) }
                    .keyboardShortcut(.defaultAction)
                Button("Use a tab here again") {
                    store.setOpensExternally(false, for: service.id)
                }
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


/// What the add buttons at the end of a section create.
enum AddKind: String, Identifiable {
    case assistant, cloud, social
    var id: String { rawValue }

    var buttonTitle: LocalizedStringKey {
        switch self {
        case .assistant: return "Add IA"
        case .cloud:     return "Add Drive"
        case .social:    return "Add.."
        }
    }

    var sheetTitle: LocalizedStringKey {
        switch self {
        case .assistant: return "Add an AI"
        case .cloud:     return "Add a Drive"
        case .social:    return "Add a Site"
        }
    }

    var note: LocalizedStringKey {
        switch self {
        case .assistant: return "It opens in its own tab, like the other assistants, and can receive files."
        case .cloud:     return "It opens in its own tab, like the other drives."
        case .social:    return "It opens in its own tab, like the other sites."
        }
    }

    var examples: (name: String, address: String) {
        switch self {
        case .assistant: return ("Perplexity", "https://www.perplexity.ai")
        case .cloud:     return ("Box", "https://app.box.com")
        case .social:    return ("Reddit", "https://www.reddit.com")
        }
    }
}

/// "Add IA", "Add Drive" and "Add..": any site that works in a browser, by its address.
struct AddAssistantSheet: View {
    var kind: AddKind = .assistant
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""

    private var url: URL? { CustomAssistants.address(from: address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(kind.sheetTitle)
                .font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text(kind.examples.name))
                TextField("Address", text: $address, prompt: Text(kind.examples.address))
            }
            Text(kind.note)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    guard let url else { return }
                    let typed = name.trimmingCharacters(in: .whitespaces)
                    let title = typed.isEmpty ? (url.host ?? "Site") : typed
                    switch kind {
                    case .assistant: ServiceStore.shared.addAssistant(name: title, url: url)
                    case .cloud:     ServiceStore.shared.addWebApp(name: title, url: url, kind: .cloud)
                    case .social:    ServiceStore.shared.addWebApp(name: title, url: url, kind: .social)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(url == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
