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
        VStack(spacing: 0) {
            PDFKitView(document: document)
            FileActionBar(file: url, onClose: nil)
        }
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

/// The bar under a file — after a download, under the file selected in
/// Files, and under a PDF: its name, one click to each assistant, a
/// preview and the Finder.
struct FileActionBar: View {
    let file: URL
    var subtitle: String? = nil
    var showsPreview = false
    /// The Files window uses the system's gray bar instead of the blue one.
    var gray = false
    var onClose: (() -> Void)?

    private var sizeText: String {
        let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                .resizable()
                .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(file.lastPathComponent)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle ?? sizeText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Text("Send to")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(Array(AIService.all.enumerated()), id: \.element.id) { index, service in
                Button {
                    ServiceStore.shared.send(file: file, to: service)
                } label: {
                    ServiceIcon(service: service, size: 22)
                        .padding(6)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help(index < 9 ? L("Send to %@ (⌃%lld in Files)", service.name, index + 1) : L("Send to %@", service.name))
            }

            Divider().frame(height: 26)

            if showsPreview {
                Button { FilePreview.show(file) } label: {
                    Label("Preview", systemImage: "eye")
                }
                .controlSize(.large)
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
            .controlSize(.large)

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Hide this bar")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .background {
            if gray {
                Rectangle().fill(.bar)
            } else {
                Color.accentColor.opacity(0.10)
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(gray ? Color(nsColor: .separatorColor) : Color.accentColor.opacity(0.35))
                .frame(height: 1)
        }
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

            FileActionBar(file: file, subtitle: nil, showsPreview: false, onClose: nil)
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
