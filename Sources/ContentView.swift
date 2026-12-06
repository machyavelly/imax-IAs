import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

struct WebViewContainer: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}

    /// A page that leaves the screen stops any audio or video it was playing.
    /// Off-screen pages are also throttled by WebKit itself.
    static func dismantleNSView(_ nsView: WKWebView, coordinator: ()) {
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

    var body: some View {
        Group {
            if service.isCustom {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.8))
                    .foregroundStyle(colorScheme == .dark ? Color.white : Color(nsColor: .secondaryLabelColor))
            } else if let image = ServiceIcons.image(for: service,
                                              style: store.iconStyle,
                                              dark: colorScheme == .dark) {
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

/// Icon for a cloud or social tab: a bundled PNG when one exists, otherwise a symbol.
struct WebAppIcon: View {
    let app: WebApp
    var size: CGFloat = 18

    @ObservedObject private var store = ServiceStore.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if let image = ServiceIcons.image(id: app.id, style: store.iconStyle,
                                              dark: colorScheme == .dark) {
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
    @State private var addingAssistant = false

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
        .sheet(isPresented: $addingAssistant) { AddAssistantSheet() }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $store.selection) {
            ForEach(store.sectionOrder) { section in
                Section {
                    sectionBody(section)
                } header: {
                    Text(section.title)
                        .contextMenu {
                            Button("Move Section Up") { store.moveSection(section, by: -1) }
                                .disabled(store.sectionOrder.first == section)
                            Button("Move Section Down") { store.moveSection(section, by: 1) }
                                .disabled(store.sectionOrder.last == section)
                        }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 290)
    }

    @ViewBuilder
    private func sectionBody(_ section: SidebarSection) -> some View {
        switch section {
        case .assistants:
            let services = AIService.all
            ForEach(services) { service in
                assistantRow(service).tag(SidebarItem.assistant(service.id))
            }
            .onMove { store.moveItems(services.map(\.id), key: "assistantOrder", from: $0, to: $1) }
            Button {
                addingAssistant = true
            } label: {
                Label("Add", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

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
            let locations = Ordering.apply(store.allLocations, key: "filesOrder") { $0.path }
            ForEach(locations) { location in
                Label(location.name, systemImage: location.symbol)
                    .tag(SidebarItem.location(location.path))
                    .contextMenu {
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([location.url])
                        }
                        if store.customLocations.contains(where: { $0.path == location.path }) {
                            Button("Remove from Files") {
                                store.removeLocation(path: location.path)
                            }
                        }
                    }
            }
            .onMove { store.moveItems(locations.map(\.path), key: "filesOrder", from: $0, to: $1) }
            Button {
                store.addLocation()
            } label: {
                Label("Add Folder…", systemImage: "plus")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

        case .cloud:
            let apps = Ordering.apply(WebApp.cloud, key: "cloudOrder") { $0.id }
            ForEach(apps) { app in
                webAppRow(app).tag(SidebarItem.cloud(app.id))
            }
            .onMove { store.moveItems(apps.map(\.id), key: "cloudOrder", from: $0, to: $1) }

        case .browser:
            let browsers = Ordering.apply(BrowserProfile.allCases, key: "browserOrder") { $0.rawValue }
            ForEach(browsers) { profile in
                browserRow(profile).tag(SidebarItem.browser(profile.rawValue))
            }
            .onMove { store.moveItems(browsers.map(\.rawValue), key: "browserOrder", from: $0, to: $1) }

        case .social:
            let apps = Ordering.apply(WebApp.social, key: "socialOrder") { $0.id }
            ForEach(apps) { app in
                webAppRow(app).tag(SidebarItem.social(app.id))
            }
            .onMove { store.moveItems(apps.map(\.id), key: "socialOrder", from: $0, to: $1) }
        }
    }

    private func browserRow(_ profile: BrowserProfile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: profile.symbol).frame(width: 18)
            Text(profile.name)
            Spacer()
            if pool.loadedIDs.contains(where: { BrowserProfile.of(targetID: $0) == profile }) {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 6, height: 6)
            }
        }
        .padding(.vertical, 2)
    }

    private func webAppRow(_ app: WebApp) -> some View {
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
            if service.isCustom {
                Divider()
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
            FileBrowserView(title: (path as NSString).lastPathComponent,
                            start: URL(fileURLWithPath: path))
                .id(path)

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


/// "+ Add" under the assistants: any AI that works in a browser, by its address.
struct AddAssistantSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""

    private var url: URL? { CustomAssistants.address(from: address) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add an AI")
                .font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text("Perplexity"))
                TextField("Address", text: $address, prompt: Text("https://www.perplexity.ai"))
            }
            Text("It opens in its own tab, like the other assistants, and can receive files.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    guard let url else { return }
                    let title = name.trimmingCharacters(in: .whitespaces)
                    ServiceStore.shared.addAssistant(name: title.isEmpty ? (url.host ?? "AI") : title, url: url)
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
