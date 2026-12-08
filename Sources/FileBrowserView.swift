import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The four ways the Finder shows a folder.
enum FileViewMode: String, CaseIterable, Identifiable {
    case icons, list, columns, gallery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .icons:   return L("Icons")
        case .list:    return L("List")
        case .columns: return L("Columns")
        case .gallery: return L("Gallery")
        }
    }

    var symbol: String {
        switch self {
        case .icons:   return "square.grid.2x2"
        case .list:    return "list.bullet"
        case .columns: return "rectangle.split.3x1"
        case .gallery: return "square.grid.3x1.below.line.grid.1x2"
        }
    }
}

struct FileEntry: Identifiable, Hashable {
    let url: URL
    let isDirectory: Bool
    let size: Int64
    let modified: Date
    /// Where an alias or symbolic link points; nil for ordinary items.
    var target: URL? = nil
    /// Whether an iCloud Drive file is on this Mac or only in the cloud.
    var cloud: CloudFiles.State = .local
    /// Finder tags, by name.
    var tags: [String] = []

    var id: String { url.path }
    /// The item to open, preview or send — the original behind an alias.
    var resolved: URL { target ?? url }
    var name: String { url.lastPathComponent }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    var sizeText: String {
        isDirectory ? "--" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        guard modified != .distantPast else { return "--" }
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: modified)
    }

    var kindText: String {
        if target != nil { return isDirectory ? L("Alias (folder)") : L("Alias") }
        if isDirectory { return L("Folder") }
        let ext = url.pathExtension
        return ext.isEmpty ? L("Document") : L("%@ file", ext.uppercased())
    }

    static let resourceKeys: Set<URLResourceKey> = [
        .isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey,
        .isAliasFileKey, .isSymbolicLinkKey, .tagNamesKey
    ]

    static func make(_ url: URL) -> FileEntry {
        let values = try? url.resourceValues(forKeys: resourceKeys)
        // Apps and other packages open as a whole, as they do in the Finder.
        var isFolder = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
        var target: URL? = nil

        // Aliases and symbolic links behave like what they point to.
        if values?.isAliasFile == true || values?.isSymbolicLink == true {
            let resolved = (try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]))
                ?? url.resolvingSymlinksInPath()
            if resolved.path != url.path {
                target = resolved
                let pointed = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                isFolder = (pointed?.isDirectory ?? false) && !(pointed?.isPackage ?? false)
            }
        }

        return FileEntry(url: url,
                         isDirectory: isFolder,
                         size: Int64(values?.fileSize ?? 0),
                         modified: values?.contentModificationDate ?? .distantPast,
                         target: target,
                         cloud: isFolder ? .local : CloudFiles.state(of: target ?? url),
                         tags: values?.tagNames ?? [])
    }

    /// Contents of a folder, folders first, as the Finder sorts them.
    static func contents(of folder: URL, showHidden: Bool) -> [FileEntry] {
        let keys = Array(FileEntry.resourceKeys)
        let fm = FileManager.default
        var urls = (try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: showHidden ? [] : [.skipsHiddenFiles]
        )) ?? []

        if folder.path == "/" {
            let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                               options: [.skipHiddenVolumes]) ?? []
            let extras = volumes.filter { $0.path != "/" }
            urls = extras + urls.filter { url in !extras.contains { $0.path == url.path } }
        }

        var entries = urls.filter { !$0.lastPathComponent.hasSuffix(".icloud") }.map(FileEntry.make)

        // Older macOS: files kept only in iCloud appear as hidden ".Name.icloud".
        if !showHidden, let all = try? fm.contentsOfDirectory(atPath: folder.path) {
            for name in all where name.hasPrefix(".") && name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                guard !real.isEmpty else { continue }
                entries.append(FileEntry(url: folder.appendingPathComponent(real),
                                         isDirectory: false, size: 0,
                                         modified: .distantPast, cloud: .inCloud))
            }
        }

        return entries.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// Lists a folder and walks anywhere under the computer's root, with the
/// Finder's back and forward history.
final class FolderBrowser: ObservableObject {
    @Published private(set) var current: URL
    @Published private(set) var entries: [FileEntry] = []
    @Published private(set) var backStack: [URL] = []
    @Published private(set) var forwardStack: [URL] = []
    @Published var showHidden = false {
        didSet { if showHidden != oldValue { reload() } }
    }

    private var watcher: DispatchSourceFileSystemObject?

    init(start: URL) {
        current = start
        reload()
    }

    deinit { watcher?.cancel() }

    /// Re-lists the folder whenever something in it changes.
    private func watch() {
        watcher?.cancel()
        let fd = Darwin.open(current.path, O_EVTONLY)
        guard fd >= 0 else { watcher = nil; return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.entries = FileEntry.contents(of: self.current, showHidden: self.showHidden)
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        watcher = source
    }

    var canGoUp: Bool { current.path != "/" }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Every move goes through here, so Back always knows where you came from.
    func go(to url: URL) {
        guard url.standardizedFileURL.path != current.standardizedFileURL.path else { return }
        backStack.append(current)
        forwardStack.removeAll()
        current = url
        reload()
    }

    func goUp() {
        guard canGoUp else { return }
        go(to: current.deletingLastPathComponent())
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(current)
        current = previous
        reload()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(current)
        current = next
        reload()
    }

    func open(_ entry: FileEntry) {
        guard entry.isDirectory else { return }
        go(to: entry.resolved)
    }

    func reload() {
        entries = FileEntry.contents(of: current, showHidden: showHidden)
        watch()
    }
}

/// Browse the Mac, work with files the way the Finder does, and hand one to an assistant.
struct FileBrowserView: View {
    let title: String
    let start: URL

    let recents: Bool

    @StateObject private var tabs: FileTabs
    @StateObject private var spotlight = SpotlightSearch()
    @StateObject private var recentFiles = RecentFiles()
    @ObservedObject private var folderSizes = FolderSizes.shared
    @AppStorage("calculateFolderSizes") private var calculateSizes = true
    @State private var showingRecents: Bool
    @State private var batchRenaming = false
    @State private var converting: FileEntry?
    @AppStorage("fileViewMode") private var modeRaw = FileViewMode.list.rawValue

    @State private var selection: FileEntry.ID?
    @State private var note = ""
    @State private var search = ""
    @State private var searchEverywhere = false
    @State private var searchTask: Task<Void, Never>?
    @State private var renamingEntry: FileEntry?
    @State private var hiddenBarFor: String?
    @State private var renameText = ""

    init(title: String, start: URL, recents: Bool = false) {
        self.title = title
        self.start = start
        self.recents = recents
        _tabs = StateObject(wrappedValue: FileTabs(start: start))
        _showingRecents = State(initialValue: recents)
    }

    /// Which sidebar place this view shows; the view stays, the place changes.
    private var placeKey: String { recents ? RecentFiles.path : start.path }

    /// The folder in the tab in front.
    private var browser: FolderBrowser { tabs.current }

    /// Spotlight results and Recents list files from many folders, so the
    /// list shows where each one is.
    private var listsManyFolders: Bool { searching || showingRecents }

    private var mode: FileViewMode { FileViewMode(rawValue: modeRaw) ?? .list }

    private var searching: Bool {
        search.trimmingCharacters(in: .whitespaces).count >= 2
    }

    private var shownEntries: [FileEntry] {
        if searching { return spotlight.results.map(FileEntry.make) }
        if showingRecents { return recentFiles.results.map(FileEntry.make) }
        return browser.entries
    }

    private var selectedEntry: FileEntry? {
        shownEntries.first { $0.id == selection }
            ?? selection.map { FileEntry.make(URL(fileURLWithPath: $0)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            if tabs.browsers.count > 1 {
                tabBar
                Divider()
            }
            if searching {
                searchScopeBar
                Divider()
            }
            content
                .overlay(alignment: .bottom) {
                    if let entry = selectedEntry, !entry.isDirectory, hiddenBarFor != entry.id {
                        FileActionBar(file: entry.resolved,
                                      subtitle: "\(entry.kindText) · \(entry.sizeText)",
                                      showsPreview: true) {
                            hiddenBarFor = entry.id
                        }
                        .transition(FileActionBar.transition)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: selectedEntry?.isDirectory == false && hiddenBarFor != selectedEntry?.id)
            Divider()
            statusBar
            pathBar
        }
        .navigationTitle(showingRecents ? L("Recents")
                         : Self.displayName(browser.current.path == "/" ? "/" : browser.current.lastPathComponent))
        .toolbar(id: "files-toolbar") { toolbarItems }
        .background {
            Button("") { browser.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .disabled(!browser.canGoUp || searching)
        }
        .sheet(item: $renamingEntry) { entry in renameSheet(entry) }
        .sheet(isPresented: $batchRenaming) {
            BatchRenameSheet(folder: browser.current, entries: shownEntries) { message in
                note = message
                browser.reload()
            }
        }
        .sheet(item: $converting) { entry in
            ConvertImageSheet(file: entry.resolved) { message in
                note = message
                browser.reload()
            }
        }
        // The sidebar moves this same view to another place instead of making
        // a new one: a new view would leave the window's toolbar empty.
        .onChange(of: placeKey) { key in
            // Read the new place from the key itself: the closure may still
            // hold the previous place's values.
            let isRecents = key == RecentFiles.path
            search = ""
            selection = nil
            showingRecents = isRecents
            if isRecents { recentFiles.start() } else { recentFiles.stop() }
            tabs.reset(to: isRecents ? FileManager.default.homeDirectoryForCurrentUser : URL(fileURLWithPath: key))
            publishSelection()
        }
        .onChange(of: tabs.active) { _ in
            selection = nil
            publishSelection()
        }
        .onReceive(NotificationCenter.default.publisher(for: .filesNewTab)) { _ in newTab(browser.current) }
        .onReceive(NotificationCenter.default.publisher(for: .filesCloseTab)) { _ in
            if tabs.browsers.count > 1 { tabs.closeCurrent() } else { NSApp.keyWindow?.performClose(nil) }
        }
        .onChange(of: selection) { _ in publishSelection() }
        .onChange(of: browser.current) { _ in publishSelection() }
        .onAppear {
            if recents { recentFiles.start() }
            publishSelection()
            SpaceBarQuickLook.shared.start()
            FileSelection.shared.viewers += 1
            FileSelection.shared.status = { message in
                note = message
                if message.isEmpty { browser.reload() }
            }
        }
        .onChange(of: search) { _ in scheduleSearch() }
        .onChange(of: searchEverywhere) { _ in scheduleSearch() }
        .onDisappear {
            searchTask?.cancel()
            spotlight.stop()
            recentFiles.stop()
            SpaceBarQuickLook.shared.stop()
            FileSelection.shared.viewers = max(0, FileSelection.shared.viewers - 1)
        }
    }

    private func publishSelection() {
        FileSelection.shared.visible = shownEntries.map(\.resolved)
        FileSelection.shared.selected = selectedEntry?.resolved
    }

    /// Waits for a pause in typing before asking Spotlight anything.
    private func scheduleSearch() {
        searchTask?.cancel()
        let text = search
        let everywhere = searchEverywhere
        let folder = browser.current
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            spotlight.search(text, in: everywhere ? nil : folder)
        }
    }

    // MARK: - Toolbar

    /// The Files toolbar is the window's own, so macOS lets you rearrange it:
    /// ⌘-drag a button, or right-click the toolbar › Customize Toolbar…
    @ToolbarContentBuilder
    private var toolbarItems: some CustomizableToolbarContent {
        navigationItems
        actionItems
    }

    @ToolbarContentBuilder
    private var navigationItems: some CustomizableToolbarContent {
        ToolbarItem(id: "files.back", placement: .navigation) {
            Button { goBack() } label: { Label("Back", systemImage: "chevron.left") }
                .disabled(!(browser.canGoBack || (recents && !showingRecents)) || searching)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back (⌘[)")
        }
        ToolbarItem(id: "files.forward", placement: .navigation) {
            Button { browser.goForward() } label: { Label("Forward", systemImage: "chevron.right") }
                .disabled(!browser.canGoForward || searching)
                .keyboardShortcut("]", modifiers: .command)
                .help("Forward (⌘])")
        }
        ToolbarItem(id: "files.hidden") {
            Button { browser.showHidden.toggle() } label: {
                Label("Hidden Files",
                      systemImage: browser.showHidden ? "square.dashed.inset.filled" : "square.dashed")
            }
            .help(browser.showHidden ? L("Hide hidden files") : L("Show hidden files"))
        }
        ToolbarItem(id: "files.view") {
            Picker("View", selection: $modeRaw) {
                ForEach(FileViewMode.allCases) { option in
                    Image(systemName: option.symbol).help(option.title).tag(option.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .help("Icons, list, columns or gallery")
        }
    }

    @ToolbarContentBuilder
    private var actionItems: some CustomizableToolbarContent {
        ToolbarItem(id: "files.newFolder") {
            Button { newFolder() } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                .help("New folder")
        }
        ToolbarItem(id: "files.newTab") {
            Button { newTab(browser.current) } label: { Label("New Tab", systemImage: "plus.square.on.square") }
                .help("New tab (⌘T)")
        }
        ToolbarItem(id: "files.batchRename") {
            Button { batchRenaming = true } label: { Label("Rename Files", systemImage: "pencil.line") }
                .disabled(!shownEntries.contains { !$0.isDirectory })
                .help("Rename several files at once")
        }
        ToolbarItem(id: "files.quickLook") {
            Button { quickLook() } label: { Label("Quick Look", systemImage: "eye") }
                .disabled(selection == nil)
                .help("Quick Look (Space or ⌘Y)")
        }
        ToolbarItem(id: "files.trash") {
            Button { trashSelection() } label: { Label("Move to Bin", systemImage: "trash") }
                .disabled(selection == nil)
                .help("Move to Bin")
        }
        ToolbarItem(id: "files.send") {
            sendMenu
        }
        ToolbarItem(id: "files.search") {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                if searching {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var sendMenu: some View {
        Menu {
            ForEach(AIService.all) { service in
                Button(service.name) { if let entry = selectedEntry { send(entry, to: service) } }
            }
        } label: {
            Label("Send to an AI", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
        .disabled(selectedEntry == nil || selectedEntry?.isDirectory == true)
        .help("Send the selected file to an assistant")
    }

    // MARK: - Header and status

    /// Shown only while a Spotlight search is running.
    private var searchScopeBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $searchEverywhere) {
                Text("This folder").tag(false)
                Text("This Mac").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            Text(spotlight.running ? L("Searching…") : L("%lld results", spotlight.results.count))
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    /// The names the Finder shows for folders whose real name is technical.
    static func displayName(_ part: String) -> String {
        switch part {
        case "/":                   return L("Computer")
        case "com~apple~CloudDocs": return "iCloud Drive"
        default:                    return part
        }
    }

    /// The Finder's path bar: every folder on the way here, clickable.
    private var pathBar: some View {
        let parts = browser.current.pathComponents
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    let url = URL(fileURLWithPath: parts[0...index].joined(separator: "/")
                        .replacingOccurrences(of: "//", with: "/"))
                    Button {
                        browser.go(to: url)
                    } label: {
                        HStack(spacing: 4) {
                            Image(nsImage: EntryThumbnail.icon(for: url, size: 14))
                                .resizable().frame(width: 14, height: 14)
                            Text(Self.displayName(part))
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(index == parts.count - 1 ? .primary : .secondary)
                    if index < parts.count - 1 {
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
    }

    /// Item count — or what just happened — centred, as in the Finder.
    private var statusBar: some View {
        ZStack {
            Text(note.isEmpty ? L("%lld items", shownEntries.count) : note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .center)
            HStack {
                Spacer()
                if !FileOps.pasteboardURLs.isEmpty && !searching {
                    Button("Paste") { paste() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(.bar)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .icons:   iconsView
        case .list:    listView
        case .columns: columnsView
        case .gallery: galleryView
        }
    }

    private var iconsView: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 12)], spacing: 14) {
                ForEach(shownEntries) { entry in
                    VStack(spacing: 5) {
                        EntryThumbnail(entry: entry, size: 64)
                            .padding(4)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selection == entry.id ? Color.primary.opacity(0.10) : .clear)
                            )
                        HStack(spacing: 3) {
                            CloudBadge(state: entry.cloud)
                            Text(entry.name)
                                .font(.system(size: 12))
                                .lineLimit(2)
                            TagDots(tags: entry.tags)
                        }
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .foregroundStyle(selection == entry.id ? Color.white : Color.primary)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(selection == entry.id ? Color.accentColor : .clear)
                            )
                    }
                    .frame(width: 112, height: 112, alignment: .top)
                    .modifier(interactions(entry))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .contextMenu { folderMenu }
    }

    private var listView: some View {
        List(shownEntries, selection: $selection) { entry in
            HStack(spacing: 0) {
                HStack(spacing: 8) {
                    EntryIcon(entry: entry, size: 16)
                    Text(entry.name).lineLimit(1)
                    TagDots(tags: entry.tags)
                    CloudBadge(state: entry.cloud)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if listsManyFolders {
                    Text(entry.url.deletingLastPathComponent().path)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(width: 230, alignment: .trailing)
                } else {
                    Text(entry.kindText).frame(width: 100, alignment: .leading)
                        .foregroundStyle(.secondary)
                    Text(sizeLabel(entry)).frame(width: 84, alignment: .trailing)
                        .monospacedDigit().foregroundStyle(.secondary)
                    Text(entry.dateText).frame(width: 136, alignment: .trailing)
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .modifier(interactions(entry))
            .tag(entry.id)
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .textBackgroundColor))
        .contextMenu { folderMenu }
    }

    private var columnsView: some View {
        ColumnsView(root: browser.current,
                    showHidden: browser.showHidden,
                    selection: $selection,
                    onOpenFolder: { browser.go(to: $0) },
                    interactions: interactions)
            .background(Color(nsColor: .textBackgroundColor))
    }

    private var galleryView: some View {
        GalleryView(entries: shownEntries,
                    selection: $selection,
                    interactions: interactions)
            .background(Color(nsColor: .textBackgroundColor))
    }

    private func interactions(_ entry: FileEntry) -> EntryInteractions {
        EntryInteractions(
            entry: entry,
            selection: $selection,
            open: {
                if listsManyFolders {
                    search = ""
                    showingRecents = false
                    browser.go(to: entry.isDirectory ? entry.resolved : entry.resolved.deletingLastPathComponent())
                } else {
                    browser.open(entry)
                }
            },
            preview: { QuickLookController.shared.show(shownEntries.map(\.resolved), current: entry.resolved) },
            rename: { renameText = entry.name; renamingEntry = entry },
            duplicate: { duplicate(entry) },
            trash: { trash([entry.url]) },
            send: { send(entry, to: $0) },
            openFile: { openFile(entry) },
            refresh: { browser.reload() },
            extras: EntryExtras(
                openInNewTab: { newTab(entry.resolved) },
                compress: { compress(entry) },
                extract: { extract(entry) },
                convert: { converting = entry },
                toggleTag: { name in
                    FileTags.toggle(name, on: entry.url)
                    browser.reload()
                }
            )
        )
    }

    /// Folders show what they hold once worked out, as the Finder does.
    private func sizeLabel(_ entry: FileEntry) -> String {
        guard entry.isDirectory else { return entry.sizeText }
        guard calculateSizes, entry.target == nil else { return "--" }
        guard let size = folderSizes.size(of: entry.url, modified: entry.modified) else { return "…" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    // MARK: - Tabs

    /// Finder-style tabs: shown once a second folder is open.
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.browsers.enumerated()), id: \.offset) { index, folder in
                FileTabButton(title: Self.displayName(folder.current.path == "/" ? "/" : folder.current.lastPathComponent),
                              active: index == tabs.active,
                              select: { tabs.active = index },
                              close: { tabs.close(index) })
                if index < tabs.browsers.count - 1 { Divider().frame(height: 16) }
            }
        }
        .frame(height: 26)
        .background(.bar)
    }

    private func newTab(_ url: URL) {
        showingRecents = false
        tabs.open(url)
    }

    private func goBack() {
        if !browser.canGoBack && recents && !showingRecents {
            showingRecents = true
        } else {
            browser.goBack()
        }
    }

    private func compress(_ entry: FileEntry) {
        note = L("Compressing %@…", entry.name)
        Archiver.compress(entry.url) { result in
            switch result {
            case .success(let url): note = L("Saved %@.", url.lastPathComponent); selection = url.path
            case .failure(let error): note = error.message
            }
            browser.reload()
        }
    }

    private func extract(_ entry: FileEntry) {
        note = L("Extracting %@…", entry.name)
        Archiver.extract(entry.resolved) { result in
            switch result {
            case .success(let url): note = L("Extracted to %@.", url.lastPathComponent); selection = url.path
            case .failure(let error): note = error.message
            }
            browser.reload()
        }
    }

    @ViewBuilder
    private var folderMenu: some View {
        Button("New Folder") { newFolder() }
        Button("Paste") { paste() }
            .disabled(FileOps.pasteboardURLs.isEmpty)
        Divider()
        Button("Rename Files…") { batchRenaming = true }
            .disabled(!shownEntries.contains { !$0.isDirectory })
        Button("Open in New Tab") { newTab(browser.current) }
        Divider()
        Button("Reveal This Folder in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([browser.current])
        }
    }

    // MARK: - Actions

    private func newFolder() {
        switch FileOps.newFolder(in: browser.current) {
        case .success(let url):
            browser.reload()
            selection = url.path
            renameText = url.lastPathComponent
            renamingEntry = FileEntry.make(url)
        case .failure(let error):
            note = error.message
        }
    }

    private func duplicate(_ entry: FileEntry) {
        switch FileOps.duplicate(entry.url) {
        case .success: browser.reload(); note = L("Duplicated %@.", entry.name)
        case .failure(let error): note = error.message
        }
    }

    private func paste() {
        switch FileOps.paste(into: browser.current) {
        case .success(let count):
            browser.reload()
            note = count == 1 ? L("Pasted 1 item.") : L("Pasted %lld items.", count)
        case .failure(let error):
            note = error.message
        }
    }

    private func trashSelection() {
        guard let entry = selectedEntry else { return }
        trash([entry.url])
    }

    private func trash(_ urls: [URL]) {
        FileOps.trash(urls) { error in
            browser.reload()
            selection = nil
            note = error ?? L("Moved to the Bin.")
        }
    }

    /// Opens a file in its usual app, downloading it from iCloud first if needed.
    private func openFile(_ entry: FileEntry) {
        let url = entry.resolved
        guard !CloudFiles.isLocal(url) else { NSWorkspace.shared.open(url); return }
        note = L("Downloading %@ from iCloud…", entry.name)
        CloudFiles.ensureLocal(url) { ok in
            browser.reload()
            note = ok ? "" : L("%@ couldn't be downloaded from iCloud.", entry.name)
            if ok { NSWorkspace.shared.open(url) }
        }
    }

    private func quickLook() {
        guard let entry = selectedEntry else { return }
        QuickLookController.shared.toggle(shownEntries.map(\.resolved), current: entry.resolved)
    }

    private func send(_ entry: FileEntry, to service: AIService) {
        guard !entry.isDirectory else { return }
        note = L("Sending %@ to %@…", entry.name, service.name)
        ServiceStore.shared.send(file: entry.resolved, to: service) { message in
            note = message
        }
    }

    private func renameSheet(_ entry: FileEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename").font(.headline)
            TextField("Name", text: $renameText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
            HStack {
                Spacer()
                Button("Cancel") { renamingEntry = nil }
                Button("Rename") {
                    switch FileOps.rename(entry.url, to: renameText) {
                    case .success(let url):
                        browser.reload()
                        selection = url.path
                        note = ""
                    case .failure(let error):
                        note = error.message
                    }
                    renamingEntry = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
    }
}

// MARK: - Thumbnail

/// Real Quick Look thumbnail when one can be made, the file's icon meanwhile.
struct EntryThumbnail: View {
    let entry: FileEntry
    let size: CGFloat
    @ObservedObject private var store = ThumbnailStore.shared

    /// Folders, disks and apps look best as their own icon; documents, images
    /// and videos get a content preview, as in the Finder.
    private var wantsPreview: Bool {
        !entry.isDirectory && entry.url.pathExtension.lowercased() != "app"
    }

    var body: some View {
        Group {
            if wantsPreview, let image = store.thumbnail(for: entry.resolved, size: size) {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: Self.icon(for: entry.resolved, size: size))
                    .resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottomLeading) {
            if entry.target != nil { AliasArrow(size: size) }
        }
    }

    /// The Finder icon, asked for at the size it will be drawn so the sharp
    /// representation is used rather than a scaled-up small one.
    static func icon(for url: URL, size: CGFloat) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: size, height: size)
        return icon
    }
}

// MARK: - Columns

/// Finder's column view: each folder opens a new column to its right.
struct ColumnsView: View {
    let root: URL
    let showHidden: Bool
    @Binding var selection: FileEntry.ID?
    let onOpenFolder: (URL) -> Void
    let interactions: (FileEntry) -> EntryInteractions

    @State private var path: [URL] = []

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.element.path) { index, folder in
                    column(folder, level: index)
                    Divider()
                }
                if let entry = selectedFileEntry {
                    preview(entry)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .onAppear { path = [] }
        .onChange(of: root) { _ in path = []; selection = nil }
    }

    private var columns: [URL] { [root] + path }

    private var selectedFileEntry: FileEntry? {
        guard let selection else { return nil }
        let entry = FileEntry.make(URL(fileURLWithPath: selection))
        return entry.isDirectory ? nil : entry
    }

    private func column(_ folder: URL, level: Int) -> some View {
        let entries = FileEntry.contents(of: folder, showHidden: showHidden)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(entries) { entry in
                    HStack(spacing: 7) {
                        EntryIcon(entry: entry, size: 16)
                        Text(entry.name).lineLimit(1).font(.callout)
                        Spacer(minLength: 2)
                        if entry.isDirectory {
                            Image(systemName: "chevron.right")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(isChosen(entry, level: level)
                                  ? Color.accentColor.opacity(0.22) : .clear)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { choose(entry, level: level) }
                    .modifier(interactions(entry))
                }
            }
            .padding(6)
        }
        .frame(width: 230)
    }

    private func isChosen(_ entry: FileEntry, level: Int) -> Bool {
        if entry.isDirectory { return path.count > level && path[level].path == entry.resolved.path }
        return selection == entry.id
    }

    private func choose(_ entry: FileEntry, level: Int) {
        selection = entry.id
        if entry.isDirectory {
            path = Array(path.prefix(level)) + [entry.resolved]
        } else {
            path = Array(path.prefix(level))
        }
    }

    private func preview(_ entry: FileEntry) -> some View {
        VStack(spacing: 10) {
            EntryThumbnail(entry: entry, size: 160)
            Text(entry.name).font(.callout.weight(.medium)).lineLimit(2)
                .multilineTextAlignment(.center)
            VStack(spacing: 3) {
                Text(entry.kindText)
                Text(entry.sizeText)
                Text(entry.dateText)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Button("Quick Look") { QuickLookController.shared.show([entry.resolved]) }
                .controlSize(.small)
            Spacer()
        }
        .padding(16)
        .frame(width: 230)
    }
}

// MARK: - Gallery

/// Finder's gallery view: one big preview with a strip of thumbnails underneath.
struct GalleryView: View {
    let entries: [FileEntry]
    @Binding var selection: FileEntry.ID?
    let interactions: (FileEntry) -> EntryInteractions

    private var current: FileEntry? {
        entries.first { $0.id == selection } ?? entries.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if let entry = current {
                VStack(spacing: 12) {
                    EntryThumbnail(entry: entry, size: 320)
                        .shadow(radius: 6, y: 3)
                    VStack(spacing: 3) {
                        Text(entry.name).font(.headline).lineLimit(1)
                        Text("\(entry.kindText) · \(entry.sizeText) · \(entry.dateText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Quick Look") {
                        QuickLookController.shared.show(entries.map(\.resolved), current: entry.resolved)
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else {
                Text("Nothing here").foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(entries) { entry in
                        VStack(spacing: 4) {
                            EntryThumbnail(entry: entry, size: 56)
                            Text(entry.name).font(.caption2).lineLimit(1).frame(width: 72)
                        }
                        .padding(5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(selection == entry.id ? Color.accentColor.opacity(0.22) : .clear)
                        )
                        .modifier(interactions(entry))
                    }
                }
                .padding(12)
            }
            .frame(height: 110)
            .background(.bar)
        }
    }
}

// MARK: - Shared row behaviour

/// Selection, double-click, dragging and the Finder-style context menu.
struct EntryInteractions: ViewModifier {
    let entry: FileEntry
    @Binding var selection: FileEntry.ID?
    let open: () -> Void
    let preview: () -> Void
    let rename: () -> Void
    let duplicate: () -> Void
    let trash: () -> Void
    let send: (AIService) -> Void
    let openFile: () -> Void
    let refresh: () -> Void
    var extras: EntryExtras? = nil

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                selection = entry.id
                if entry.isDirectory { open() } else { openFile() }
            }
            .onTapGesture {
                selection = entry.id
                if let editor = NSApp.keyWindow?.firstResponder as? NSText, editor.string.isEmpty {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                }
            }
            .onDrag { NSItemProvider(contentsOf: entry.resolved) ?? NSItemProvider() }
            .contextMenu {
                if entry.isDirectory {
                    Button("Open") { open() }
                    if let extras { Button("Open in New Tab") { extras.openInNewTab() } }
                } else {
                    Menu("Send to an AI") {
                        ForEach(Array(AIService.all.enumerated()), id: \.element.id) { index, service in
                            if index < 9 {
                                Button(service.name) { send(service) }
                                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                            } else {
                                Button(service.name) { send(service) }
                            }
                        }
                    }
                    Divider()
                    Button("Quick Look") { preview() }
                    Button("Open with Default App") { openFile() }
                    if entry.target != nil {
                        Button("Show Original") {
                            NSWorkspace.shared.activateFileViewerSelecting([entry.resolved])
                        }
                    }
                }
                if entry.cloud != .local {
                    Button("Download Now") {
                        CloudFiles.download(entry.resolved)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { refresh() }
                    }
                } else if !entry.isDirectory && CloudFiles.isInICloud(entry.resolved) {
                    Button("Remove Download") {
                        _ = CloudFiles.removeDownload(entry.resolved)
                        refresh()
                    }
                }
                Divider()
                Button("Rename…") { rename() }
                Button("Duplicate") { duplicate() }
                Button("Copy") { FileOps.copyToPasteboard([entry.url]) }
                Button("Move to Bin") { trash() }
                if let extras {
                    Divider()
                    if Archiver.isZip(entry.resolved) {
                        Button("Extract") { extras.extract() }
                    }
                    Button(L("Compress “%@”", entry.name)) { extras.compress() }
                    if !entry.isDirectory && ImageConverter.isImage(entry.resolved) {
                        Button("Convert Image…") { extras.convert() }
                    }
                    Menu("Tags") {
                        ForEach(FileTags.standard) { tag in
                            Toggle(isOn: Binding(get: { entry.tags.contains(tag.name) },
                                                 set: { _ in extras.toggleTag(tag.name) })) {
                                Label {
                                    Text(tag.name)
                                } icon: {
                                    Image(nsImage: FileTabButton.dot(tag.color))
                                }
                            }
                        }
                    }
                }
                Divider()
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([entry.url])
                }
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(entry.url.path, forType: .string)
                }
            }
    }
}


/// The Finder's little cloud next to files that live only in iCloud.
struct CloudBadge: View {
    let state: CloudFiles.State

    var body: some View {
        switch state {
        case .local:
            EmptyView()
        case .inCloud:
            Image(systemName: "icloud.and.arrow.down")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("In iCloud — downloads when you open it")
        case .downloading:
            Image(systemName: "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("Downloading from iCloud…")
        }
    }
}


/// A small icon for list rows: the original's icon when the item is an alias,
/// with the alias arrow on top, as in the Finder.
struct EntryIcon: View {
    let entry: FileEntry
    let size: CGFloat

    var body: some View {
        Image(nsImage: EntryThumbnail.icon(for: entry.resolved, size: size))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .overlay(alignment: .bottomLeading) {
                if entry.target != nil { AliasArrow(size: size) }
            }
    }
}

/// The Finder's alias badge: a small curved arrow in the bottom-left corner.
struct AliasArrow: View {
    let size: CGFloat

    var body: some View {
        Image(systemName: "arrow.up.right")
            .font(.system(size: max(5, size * 0.22), weight: .heavy))
            .foregroundStyle(.black)
            .padding(max(1, size * 0.04))
            .background(Color.white, in: RoundedRectangle(cornerRadius: max(1, size * 0.05)))
            .shadow(color: .black.opacity(0.25), radius: 0.5)
    }
}


/// Things only the Files browser offers from an item's right-click menu.
struct EntryExtras {
    let openInNewTab: () -> Void
    let compress: () -> Void
    let extract: () -> Void
    let convert: () -> Void
    let toggleTag: (String) -> Void
}

/// One tab in the Files tab bar.
struct FileTabButton: View {
    let title: String
    let active: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        ZStack {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 22)
            HStack {
                if hovering {
                    Button(action: close) {
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .buttonStyle(.borderless)
                    .help("Close Tab")
                }
                Spacer()
            }
            .padding(.leading, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(active ? Color.primary.opacity(0.06) : .clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
    }

    /// A round colour swatch for menus, which can't draw SwiftUI shapes.
    static func dot(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        return image
    }
}
