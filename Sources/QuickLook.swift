import AppKit
import Quartz

/// Drives the system Quick Look panel — the same floating panel the Finder opens
/// with the Space bar or ⌘Y — instead of drawing a preview window of our own.
///
/// The panel finds its controller through the application delegate (see
/// `AppDelegate`), which is always at the end of the responder chain — unlike
/// a SwiftUI window's own chain, which SwiftUI may rebuild at any time.
final class QuickLookController: NSResponder, QLPreviewPanelDataSource, QLPreviewPanelDelegate {

    static let shared = QuickLookController()

    private var items: [URL] = []
    private var startIndex = 0

    override init() {
        super.init()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    /// Shows `urls` in the panel, starting at `current`. The arrow keys then step
    /// through the rest, as they do in the Finder.
    func show(_ urls: [URL], current: URL? = nil) {
        let files = urls.filter { !$0.hasDirectoryPath }
        guard !files.isEmpty else { return }

        items = files
        startIndex = current.flatMap { url in files.firstIndex { $0.path == url.path } } ?? 0

        // A file that lives only in iCloud has nothing to preview yet.
        let shown = files[startIndex]
        if !CloudFiles.isLocal(shown) {
            AppLog.quickLook("show: \(shown.path) is only in iCloud, downloading first")
            FileSelection.shared.status?(L("Downloading %@ from iCloud…", shown.lastPathComponent))
            CloudFiles.ensureLocal(shown) { [weak self] ok in
                FileSelection.shared.status?(ok ? "" : L("%@ couldn't be downloaded from iCloud.", shown.lastPathComponent))
                if ok { self?.present() }
            }
            return
        }
        present()
    }

    private func present() {
        guard let panel = QLPreviewPanel.shared() else {
            AppLog.quickLook("show: QLPreviewPanel.shared() returned nil")
            return
        }
        AppLog.quickLook("show: \(items.count) items, start \(startIndex) = \(items[startIndex].path), panel visible \(panel.isVisible)")

        if panel.isVisible {
            panel.reloadData()
            panel.currentPreviewItemIndex = startIndex
        } else {
            panel.makeKeyAndOrderFront(nil)
        }

        // Should the panel not have asked anyone for control, hand it the data.
        if panel.dataSource == nil {
            AppLog.quickLook("show: no controller was asked, setting the data source directly")
            panel.dataSource = self
            panel.delegate = self
            panel.reloadData()
            panel.currentPreviewItemIndex = startIndex
        }
    }

    func toggle(_ urls: [URL], current: URL? = nil) {
        if let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.orderOut(nil)
        } else {
            show(urls, current: current)
        }
    }

    // MARK: - Panel control

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        AppLog.quickLook("begin control")
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        AppLog.quickLook("end control")
        panel.dataSource = nil
        panel.delegate = nil
    }

    // MARK: - Data source

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        items.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard items.indices.contains(index) else { return nil }
        let url = items[index]
        AppLog.quickLook("item \(index): \(url.path) exists \(FileManager.default.fileExists(atPath: url.path)) local \(CloudFiles.isLocal(url))")
        return url as NSURL
    }
}

/// What the file browser currently shows and has selected, so the ⌘Y menu
/// command can reach it from anywhere in the app.
final class FileSelection {
    static let shared = FileSelection()

    var visible: [URL] = []
    var selected: URL?
    /// Lets the file browser show progress, such as an iCloud download.
    var status: ((String) -> Void)?

    /// How many file browsers are on screen; shortcuts act only while one is.
    var viewers = 0

    func quickLook() {
        guard let selected else { return }
        QuickLookController.shared.toggle(visible, current: selected)
    }

    /// ⌃1–⌃4: sends the selected file straight to an assistant.
    func send(toAssistantAt index: Int) {
        guard viewers > 0, AIService.all.indices.contains(index) else { return }
        let service = AIService.all[index]
        guard let selected, !selected.hasDirectoryPath,
              (try? selected.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true else {
            ServiceStore.shared.notify(L("Select a file in Files first."))
            return
        }
        status?(L("Sending %@ to %@…", selected.lastPathComponent, service.name))
        ServiceStore.shared.send(file: selected, to: service)
    }
}

/// Space bar opens and closes Quick Look, as in the Finder. Active only while a
/// file browser is on screen; a space typed into a field with text in it stays a space.
final class SpaceBarQuickLook {

    static let shared = SpaceBarQuickLook()

    private var monitor: Any?
    private var users = 0

    func start() {
        users += 1
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 49,                       // Space
                  !event.isARepeat,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            else { return event }

            let panelVisible = QLPreviewPanel.sharedPreviewPanelExists()
                && (QLPreviewPanel.shared()?.isVisible ?? false)

            if panelVisible {
                QLPreviewPanel.shared()?.orderOut(nil)
                return nil
            }

            // Someone typing: a field editor with text in it keeps the space.
            if let editor = NSApp.keyWindow?.firstResponder as? NSText, !editor.string.isEmpty {
                return event
            }

            guard FileSelection.shared.selected != nil else { return event }
            NSApp.keyWindow?.makeFirstResponder(nil)       // leave the empty search field
            FileSelection.shared.quickLook()
            return nil
        }
    }

    func stop() {
        users = max(0, users - 1)
        guard users == 0, let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }
}


/// The application delegate is where the Quick Look panel reliably looks for
/// its controller, so it answers for the panel and passes the work along.
final class AppDelegate: NSObject, NSApplicationDelegate {

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.beginPreviewPanelControl(panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        QuickLookController.shared.endPreviewPanelControl(panel)
    }
}
