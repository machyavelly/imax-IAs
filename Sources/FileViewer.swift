import AppKit
import AVKit
import PDFKit
import SwiftUI

/// Opens a file for viewing: PDFs in a PDFKit window of their own — the engine
/// Preview uses — and everything else in the system Quick Look panel.
enum FilePreview {

    static func show(_ url: URL, among others: [URL] = []) {
        if url.pathExtension.lowercased() == "pdf" || FileTypes.sniffFile(url) == "pdf" {
            if PDFViewerWindow.shared.show(url) { return }
        }
        QuickLookController.shared.show(others.isEmpty ? [url] : others, current: url)
    }
}

/// A plain window with the PDF, page thumbnails off, and the send bar under it.
final class PDFViewerWindow: NSObject, NSWindowDelegate {

    static let shared = PDFViewerWindow()
    private var window: NSWindow?

    @discardableResult
    func show(_ url: URL) -> Bool {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
        guard let document = PDFDocument(url: url) else {
            AppLog.quickLook("pdf: couldn't open \(url.path) (\(bytes) bytes, starts with \(FileTypes.headerHex(url)))")
            ServiceStore.shared.notify(L("%@ isn't a readable PDF — it may be damaged or still downloading.", url.lastPathComponent))
            return false
        }
        AppLog.quickLook("pdf: opened \(url.path), \(document.pageCount) pages, \(bytes) bytes")

        let content = NSHostingView(rootView: PDFViewerContent(url: url, document: document))
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 900),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("iMaxPDFViewer")
            self.window = window
        }
        window?.title = url.lastPathComponent
        window?.representedURL = url
        window?.contentView = content
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
    }
}

private struct PDFViewerContent: View {
    let url: URL
    let document: PDFDocument

    var body: some View {
        PDFKitView(document: document)
            .overlay(alignment: .bottom) { FileActionBar(file: url, onClose: nil) }
            .frame(minWidth: 480, minHeight: 420)
    }
}

struct PDFKitView: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .windowBackgroundColor
        view.document = document
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document !== document { view.document = document }
    }
}

/// The floating panel for a file — after a download, for the file selected in
/// Files, and over a PDF: its name, one click to each assistant, a preview and
/// the Finder. Small, translucent and centred at the bottom of the window, the
/// same everywhere in the app.
struct FileActionBar: View {
    let file: URL
    var subtitle: String? = nil
    var showsPreview = false
    var onClose: (() -> Void)?

    private var sizeText: String {
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                .resizable()
                .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(file.lastPathComponent)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle ?? sizeText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: 220, alignment: .leading)
            .help(file.lastPathComponent)

            PanelDivider()

            HStack(spacing: 2) {
                ForEach(Array(AIService.all.enumerated()), id: \.element.id) { index, service in
                    PanelButton(help: index < 9 ? L("Send to %@ (⌃%lld in Files)", service.name, index + 1)
                                                : L("Send to %@", service.name)) {
                        ServiceStore.shared.send(file: file, to: service)
                    } label: {
                        ServiceIcon(service: service, size: 18)
                    }
                }
            }

            PanelDivider()

            HStack(spacing: 2) {
                if showsPreview {
                    PanelButton(help: L("Preview")) { FilePreview.show(file) } label: {
                        Image(systemName: "eye")
                    }
                }
                PanelButton(help: L("Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                } label: {
                    Image(systemName: "folder")
                }
                if let onClose {
                    PanelButton(help: L("Hide this bar")) { onClose() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        .padding(.horizontal, 16)
        .padding(.bottom, 14)
    }
}

extension FileActionBar {
    /// How the panel comes and goes: up from the bottom edge, fading.
    static let transition = AnyTransition.move(edge: .bottom).combined(with: .opacity)
}

private struct PanelDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1, height: 20)
    }
}

/// An icon-only button in the floating panel, highlighted under the pointer.
private struct PanelButton<Label: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
                .background(Color.primary.opacity(hovering ? 0.10 : 0),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}


/// A file shown inside a Social tab, over the chat: PDFs, photos and videos
/// right there; anything else in Quick Look. Close returns to the chat as it was.
struct InlineFileView: View {
    let file: URL
    var onClose: () -> Void

    private var kind: String {
        let ext = file.pathExtension.lowercased()
        if ext == "pdf" || FileTypes.sniffFile(file) == "pdf" { return "pdf" }
        if ["jpg", "jpeg", "png", "gif", "heic", "webp", "tiff", "bmp"].contains(ext) { return "image" }
        if ["mp4", "mov", "m4v"].contains(ext) { return "video" }
        return "other"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button(action: onClose) {
                    Label("Back to chat", systemImage: "chevron.left")
                }
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Text(file.lastPathComponent)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button { NSWorkspace.shared.open(file) } label: {
                    Label("Open in Preview", systemImage: "arrow.up.forward.app")
                }
                .controlSize(.large)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            Group {
                switch kind {
                case "pdf":
                    if let document = PDFDocument(url: file) {
                        PDFKitView(document: document)
                    } else {
                        unreadable
                    }
                case "image":
                    if let image = NSImage(contentsOf: file) {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(20)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        unreadable
                    }
                case "video":
                    VideoPlayer(player: AVPlayer(url: file))
                default:
                    VStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                            .resizable().frame(width: 96, height: 96)
                        Button("Quick Look") { QuickLookController.shared.show([file]) }
                            .controlSize(.large)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottom) {
                FileActionBar(file: file, subtitle: nil, showsPreview: false, onClose: nil)
            }
        }
    }

    private var unreadable: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.questionmark").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("This file can't be shown here.").font(.headline)
            Button("Open in Preview") { NSWorkspace.shared.open(file) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
