import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// One browser of the Browser section (Safari or Chrome): tabs, an address bar
/// and a toolbar you can rearrange.
struct BrowserView: View {
    @ObservedObject private var pool = WebViewPool.shared
    @ObservedObject var tabs: BrowserTabs
    @ObservedObject private var store = ServiceStore.shared

    @ObservedObject private var bookmarks = BookmarkStore.shared

    @State private var address = ""
    @State private var editing = false
    @FocusState private var addressFocused: Bool
    @FocusState private var findFocused: Bool
    @State private var managingBookmarks = false
    /// Safari's favorites panel, open while the address field is being edited.
    @State private var showFavorites = false

    private var tab: BrowserTabItem { tabs.current ?? tabs.tabs[0] }
    private var webView: WKWebView { pool.webView(for: tab.target) }
    private var currentURL: URL? { pool.urls[tab.targetID] }

    var body: some View {
        VStack(spacing: 0) {
            progressLine
            tabBar
            if store.showFindBar {
                findBar
            }
            ZStack {
                WebViewContainer(webView: webView)
                    .id(tab.targetID)
                if let message = pool.failures[tab.targetID] {
                    failure(message)
                }
            }
            .overlay(alignment: .top) {
                if showFavorites {
                    FavoritesPanel(filter: typedFilter) { url in
                        closeFavorites()
                        pool.load(url, in: tab.targetID)
                    }
                    .padding(.horizontal, 20)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: showFavorites)
        }
        .navigationTitle(pool.siteNames[tab.targetID] ?? SiteName.from(currentURL ?? BrowserTab.home))
        // Each browser has its own toolbar: sharing one between Safari and Chrome
        // made macOS drop every button when switching between them.
        .toolbar(id: tabs.profile == .safari ? "safari-toolbar" : "chrome-toolbar") { windowToolbar }
        .onChange(of: currentURL) { url in
            if !editing { address = url?.absoluteString ?? "" }
        }
        .onChange(of: tabs.selected) { _ in
            address = pool.urls[tab.targetID]?.absoluteString ?? ""
        }
        .onAppear { address = currentURL?.absoluteString ?? BrowserTab.home.absoluteString }
        .onChange(of: store.addressFocusRequest) { _ in addressFocused = true }
        .onChange(of: addressFocused) { focused in showFavorites = focused }
        .onChange(of: editing) { value in if value { showFavorites = true } }
        .onChange(of: store.showFindBar) { visible in findFocused = visible }
        .sheet(isPresented: $managingBookmarks) {
            BookmarksManager(open: { url in
                pool.load(url, in: tab.targetID)
                managingBookmarks = false
            })
        }
    }

    // MARK: - Progress and find

    /// Safari's thin blue line while a page loads.
    private var progressLine: some View {
        let value = pool.progress[tab.targetID] ?? 1
        let loading = pool.loadingIDs.contains(tab.targetID) && value < 1
        return GeometryReader { geometry in
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: geometry.size.width * CGFloat(loading ? max(value, 0.08) : 0))
                .animation(.easeOut(duration: 0.2), value: value)
        }
        .frame(height: 2)
        .opacity(loading ? 1 : 0)
    }

    /// ⌘F: find on this page.
    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find on page", text: $store.findText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 280)
                .focused($findFocused)
                .onSubmit { store.find() }
                .onChange(of: store.findText) { _ in store.find() }
            if !store.findText.isEmpty && !store.findMatched {
                Text("Not found").font(.caption).foregroundStyle(.secondary)
            }
            Button { store.find(backwards: true) } label: { Image(systemName: "chevron.up") }
                .help("Previous (⇧⌘G)")
            Button { store.find() } label: { Image(systemName: "chevron.down") }
                .help("Next (⌘G)")
            Spacer()
            Button("Done") { store.showFindBar = false }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Bookmarks

    /// What was typed in the address field, as opposed to the page's own address.
    private var typedFilter: String {
        address == (currentURL?.absoluteString ?? "") ? "" : address
    }

    private func closeFavorites() {
        showFavorites = false
        addressFocused = false
        editing = false
    }

    private func toggleBookmark() {
        guard let url = currentURL else { return }
        _ = url
        bookmarks.togglePage(in: tab.targetID)
    }

    // MARK: - Tabs

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tabs.tabs) { item in
                    HStack(spacing: 6) {
                        if pool.loadingIDs.contains(item.targetID) {
                            ProgressView().controlSize(.small).scaleEffect(0.5).frame(width: 12)
                        } else {
                            Image(systemName: "globe").font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(tabs.title(for: item))
                            .font(.caption)
                            .lineLimit(1)
                            .frame(maxWidth: 150)
                        Button { tabs.close(item.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 8))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(tabs.selected == item.id
                                  ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.25)
                                  : Color(nsColor: .controlBackgroundColor))
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { tabs.selected = item.id }
                    .contextMenu {
                        Button("Close Tab") { tabs.close(item.id) }
                        Button("New Tab") { tabs.newTab() }
                    }
                }

                Button { tabs.newTab() } label: { Image(systemName: "plus") }
                    .buttonStyle(.plain)
                    .help("New tab (⌘T)")
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(.bar)
    }

    // MARK: - Toolbar, in the order set in Preferences

    /// The browser's buttons live in the window's own toolbar, so macOS lets
    /// you rearrange them: ⌘-drag a button, or right-click the toolbar and
    /// choose Customize Toolbar…, exactly as in Safari and the Finder.
    @ToolbarContentBuilder
    private var windowToolbar: some CustomizableToolbarContent {
        // SwiftUI takes at most ten items per block, so the toolbar is two groups.
        navigationItems
        actionItems
    }

    @ToolbarContentBuilder
    private var navigationItems: some CustomizableToolbarContent {
        ToolbarItem(id: "back") {
            controlView(.back)
        }
        ToolbarItem(id: "forward") {
            controlView(.forward)
        }
        ToolbarItem(id: "reload") {
            controlView(.reload)
        }
        ToolbarItem(id: "address") {
            controlView(.address)
                .frame(minWidth: 240, idealWidth: 520, maxWidth: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var actionItems: some CustomizableToolbarContent {
        ToolbarItem(id: "bookmark") {
            controlView(.bookmark)
        }
        ToolbarItem(id: "bookmarks") {
            controlView(.bookmarks)
        }
        ToolbarItem(id: "newTab") {
            controlView(.newTab)
        }
        ToolbarItem(id: "home") {
            controlView(.home)
        }
        ToolbarItem(id: "sendToAI") {
            SendToAIMenu(targetID: tab.targetID)
        }
        ToolbarItem(id: "menu") {
            controlView(.menu)
        }
    }

    @ViewBuilder
    private func controlView(_ control: BrowserControl) -> some View {
        switch control {
        case .back:
            Button { webView.goBack() } label: { Label("Back", systemImage: control.symbol) }
                .disabled(!webView.canGoBack)
                .help("Back")
        case .forward:
            Button { webView.goForward() } label: { Label("Forward", systemImage: control.symbol) }
                .disabled(!webView.canGoForward)
                .help("Forward")
        case .reload:
            Button {
                if pool.loadingIDs.contains(tab.targetID) { webView.stopLoading() } else { webView.reload() }
            } label: {
                Image(systemName: pool.loadingIDs.contains(tab.targetID) ? "xmark" : control.symbol)
            }
            .help("Reload")
        case .home:
            Button { pool.load(BrowserTab.home, in: tab.targetID) } label: {
                Image(systemName: control.symbol)
            }
            .help("Home page")
        case .bookmark:
            Button { toggleBookmark() } label: {
                Image(systemName: bookmarks.contains(currentURL) ? "star.fill" : "star")
            }
            .help(bookmarks.contains(currentURL) ? L("Remove bookmark") : L("Bookmark this page (⌘D)"))
        case .bookmarks:
            Button { managingBookmarks = true } label: { Label("Bookmarks", systemImage: control.symbol) }
                .help("Manage bookmarks")
        case .newTab:
            Button { tabs.newTab() } label: { Label("New Tab", systemImage: control.symbol) }
                .help("New tab (⌘T)")
        case .address:
            TextField("Search or enter address", text: $address, onEditingChanged: { editing = $0 })
                .textFieldStyle(.roundedBorder)
                .focused($addressFocused)
                .onSubmit(go)
                .onExitCommand { closeFavorites() }
        case .share:
            EmptyView()
        case .menu:
            Menu {
                Button("New Tab") { tabs.newTab() }
                Button("Close Tab") { tabs.closeCurrent() }
                Divider()
                Button("Copy Link") {
                    guard let url = currentURL else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
                Button("Bookmark This Page") { toggleBookmark() }
                Button("Manage Bookmarks…") { managingBookmarks = true }
                if AdBlocker.shared.enabled, currentURL?.host != nil {
                    Divider()
                    Button {
                        AdBlocker.shared.toggleAllowed(currentURL)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { webView.reload() }
                    } label: {
                        Text(AdBlocker.shared.isAllowed(currentURL)
                             ? LocalizedStringKey("Block Ads on This Site")
                             : LocalizedStringKey("Allow Ads on This Site"))
                    }
                }
                Button("Import Bookmarks…") { bookmarks.importWithPanel { store.notify($0) } }
                Button("Export Bookmarks…") { bookmarks.exportWithPanel { store.notify($0) } }
                Divider()
                Button("Set Current Page as Home") {
                    guard let url = currentURL else { return }
                    UserDefaults.standard.set(url.absoluteString, forKey: BrowserTab.homeKey)
                }
                Divider()
                Button("Unload This Tab") { pool.unload(tab.targetID) }
            } label: {
                Image(systemName: control.symbol)
            }
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "globe.badge.chevron.backward")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("This page didn't load").font(.title3.weight(.semibold))
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            Button("Reload") { webView.reload() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(30)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func go() {
        guard let url = BrowserTab.resolve(address) else { return }
        closeFavorites()
        _ = webView
        pool.load(url, in: tab.targetID)
    }
}

/// A site shown in its own tab (cloud drives, social networks).
struct WebAppView: View {
    let app: WebApp
    @ObservedObject private var pool = WebViewPool.shared
    @State private var dismissedDownload: URL?

    var body: some View {
        ZStack {
            page
            if let shown = pool.inlinePreview[app.id] {
                InlineFileView(file: shown) { pool.inlinePreview[app.id] = nil }
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.2), value: pool.inlinePreview[app.id])
        .overlay(alignment: .bottom) {
            if pool.inlinePreview[app.id] == nil, let file = pool.lastDownload[app.id], file != dismissedDownload {
                FileActionBar(file: file, subtitle: L("Downloaded"), showsPreview: true) {
                    dismissedDownload = file
                }
                .transition(FileActionBar.transition)
            }
        }
        .animation(.easeOut(duration: 0.18), value: pool.lastDownload[app.id])
        .animation(.easeOut(duration: 0.18), value: dismissedDownload)
        .ignoresSafeArea(edges: .top)
    }

    private var page: some View {
        ZStack {
            WebViewContainer(webView: pool.webView(for: app.target))
                .id(app.id)
            if let message = pool.failures[app.id] {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                    Text("\(app.name) didn't load")
                        .font(.title3.weight(.semibold))
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                    HStack {
                        Button("Reload") { pool.retry(app.target) }
                            .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(30)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(app.name)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { pool.existingWebView(for: app.id)?.goBack() } label: {
                    Label("Back", systemImage: "chevron.left").labelStyle(.iconOnly)
                }
                Button { pool.existingWebView(for: app.id)?.goForward() } label: {
                    Label("Forward", systemImage: "chevron.right").labelStyle(.iconOnly)
                }
            }
            ToolbarItemGroup {
                Button { pool.existingWebView(for: app.id)?.reloadFromOrigin() } label: {
                    Label("Reload", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                }
                SendToAIMenu(targetID: app.id, sharesPage: !app.isSocial)
                    .labelStyle(.iconOnly)
            }
        }
        .labelStyle(.iconOnly)
    }
}


/// One bookmark in the bar: favicon, name, or both.
struct BookmarkLabel: View {
    let item: Bookmark
    let style: BookmarkStyle
    @ObservedObject private var favicons = FaviconStore.shared

    var body: some View {
        HStack(spacing: 5) {
            if style != .nameOnly {
                Group {
                    if let icon = favicons.icon(for: item) {
                        Image(nsImage: icon).resizable().interpolation(.high)
                    } else {
                        Image(systemName: "globe").resizable().foregroundStyle(.secondary)
                    }
                }
                .aspectRatio(contentMode: .fit)
                .frame(width: 14, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            if style != .iconOnly {
                Text(item.title)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(maxWidth: 150)
            }
        }
    }
}
