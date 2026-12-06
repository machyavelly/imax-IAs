import AppKit
import Foundation
import Quartz
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// What a failed file operation reports back.
struct FileOpError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Finder-style file operations, each returning an error message when it fails.
enum FileOps {

    static func newFolder(in directory: URL) -> Result<URL, FileOpError> {
        var name = L("untitled folder")
        var index = 2
        var url = directory.appendingPathComponent(name)
        while FileManager.default.fileExists(atPath: url.path) {
            name = L("untitled folder %lld", index)
            url = directory.appendingPathComponent(name)
            index += 1
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            return .success(url)
        } catch {
            return .failure(FileOpError(message: error.localizedDescription))
        }
    }

    static func rename(_ url: URL, to name: String) -> Result<URL, FileOpError> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(FileOpError(message: L("The name can't be empty."))) }
        let target = url.deletingLastPathComponent().appendingPathComponent(trimmed)
        guard target != url else { return .success(url) }
        guard !FileManager.default.fileExists(atPath: target.path) else {
            return .failure(FileOpError(message: L("An item named %@ already exists here.", trimmed)))
        }
        do {
            try FileManager.default.moveItem(at: url, to: target)
            return .success(target)
        } catch {
            return .failure(FileOpError(message: error.localizedDescription))
        }
    }

    static func duplicate(_ url: URL) -> Result<URL, FileOpError> {
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var index = 1
        var target = url
        repeat {
            let suffix = index == 1 ? " " + L("copy") : " " + L("copy %lld", index)
            var name = base + suffix
            if !ext.isEmpty { name += "." + ext }
            target = url.deletingLastPathComponent().appendingPathComponent(name)
            index += 1
        } while FileManager.default.fileExists(atPath: target.path)

        do {
            try FileManager.default.copyItem(at: url, to: target)
            return .success(target)
        } catch {
            return .failure(FileOpError(message: error.localizedDescription))
        }
    }

    /// Moves to the Trash, like the Finder's Move to Bin.
    static func trash(_ urls: [URL], completion: @escaping (String?) -> Void) {
        NSWorkspace.shared.recycle(urls) { _, error in
            DispatchQueue.main.async { completion(error?.localizedDescription) }
        }
    }

    static func copyToPasteboard(_ urls: [URL]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls.map { $0 as NSURL })
    }

    static var pasteboardURLs: [URL] {
        (NSPasteboard.general.readObjects(forClasses: [NSURL.self]) as? [URL]) ?? []
    }

    static func paste(into directory: URL) -> Result<Int, FileOpError> {
        let sources = pasteboardURLs
        guard !sources.isEmpty else { return .failure(FileOpError(message: L("There's nothing to paste."))) }
        var pasted = 0
        for source in sources {
            var target = directory.appendingPathComponent(source.lastPathComponent)
            var index = 2
            while FileManager.default.fileExists(atPath: target.path) {
                let base = source.deletingPathExtension().lastPathComponent
                let ext = source.pathExtension
                var name = "\(base) \(index)"
                if !ext.isEmpty { name += "." + ext }
                target = directory.appendingPathComponent(name)
                index += 1
            }
            do {
                try FileManager.default.copyItem(at: source, to: target)
                pasted += 1
            } catch {
                return .failure(FileOpError(message: error.localizedDescription))
            }
        }
        return .success(pasted)
    }
}

// MARK: - Spotlight

/// Searches with Spotlight, the same index the Finder's search field uses.
/// The query runs on its own queue and does not subscribe to live updates, so
/// typing never blocks the window.
final class SpotlightSearch: ObservableObject {

    @Published private(set) var results: [URL] = []
    @Published private(set) var running = false

    private let query = NSMetadataQuery()
    private let queue = OperationQueue()
    private var observer: NSObjectProtocol?

    init() {
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        query.operationQueue = queue
        query.notificationBatchingInterval = 0.5

        observer = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: query,
            queue: .main
        ) { [weak self] _ in
            self?.collect()
        }
    }

    deinit {
        query.stop()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// `folder` limits the search to one place; nil searches the whole Mac.
    func search(_ text: String, in folder: URL?) {
        stop()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }

        // Matching the file name is far cheaper than matching display names.
        query.predicate = NSPredicate(format: "kMDItemFSName LIKE[cd] %@", "*\(trimmed)*")
        if let folder {
            query.searchScopes = [folder]
        } else {
            query.searchScopes = [NSMetadataQueryLocalComputerScope]
        }
        query.sortDescriptors = []
        running = true
        queue.addOperation { [weak self] in
            self?.query.start()
        }
    }

    func stop() {
        queue.addOperation { [weak self] in
            guard let self, self.query.isStarted else { return }
            self.query.stop()
        }
        running = false
        results = []
    }

    private func collect() {
        query.disableUpdates()
        let count = min(query.resultCount, 200)
        var found: [URL] = []
        found.reserveCapacity(count)
        for index in 0..<count {
            if let item = query.result(at: index) as? NSMetadataItem,
               let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                found.append(URL(fileURLWithPath: path))
            }
        }
        results = found.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        running = false
        // One shot: no live updates, so the list stays still while you read it.
        queue.addOperation { [weak self] in self?.query.stop() }
    }
}

// MARK: - Thumbnails

/// Finder-quality thumbnails for the gallery and icon views.
final class ThumbnailStore: ObservableObject {

    static let shared = ThumbnailStore()

    @Published private(set) var images: [String: NSImage] = [:]
    private var pending: Set<String> = []

    func thumbnail(for url: URL, size: CGFloat) -> NSImage? {
        let key = "\(url.path)#\(Int(size))"
        if let image = images[key] { return image }
        guard !pending.contains(key) else { return nil }
        pending.insert(key)

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: size, height: size),
            scale: 2,
            representationTypes: .all
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            guard let self else { return }
            let image = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
            DispatchQueue.main.async {
                self.images[key] = image
                self.pending.remove(key)
            }
        }
        return nil
    }
}

// MARK: - iCloud

/// Files in iCloud Drive can be in the cloud only, with nothing on disk yet.
/// Before anything opens, previews or sends one, it is downloaded first.
enum CloudFiles {

    enum State {
        case local          // ordinary file, or iCloud file already on this Mac
        case inCloud        // iCloud file not downloaded
        case downloading
    }

    static func state(of url: URL) -> State {
        // Older macOS versions keep a ".Name.icloud" placeholder instead.
        let placeholder = url.deletingLastPathComponent()
            .appendingPathComponent("." + url.lastPathComponent + ".icloud")
        if !FileManager.default.fileExists(atPath: url.path),
           FileManager.default.fileExists(atPath: placeholder.path) {
            return .inCloud
        }

        let fresh = URL(fileURLWithPath: url.path)     // no cached values
        let values = try? fresh.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .ubiquitousItemIsDownloadingKey
        ])
        guard values?.isUbiquitousItem == true else { return .local }
        if values?.ubiquitousItemDownloadingStatus == .current { return .local }
        return values?.ubiquitousItemIsDownloading == true ? .downloading : .inCloud
    }

    static func isLocal(_ url: URL) -> Bool { state(of: url) == .local }

    static func isInICloud(_ url: URL) -> Bool {
        let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem == true
    }

    /// Downloads the file if needed, then calls back on the main queue —
    /// true once it is on this Mac, false if it never arrived.
    static func ensureLocal(_ url: URL, timeout: TimeInterval = 300,
                            completion: @escaping (Bool) -> Void) {
        guard !isLocal(url) else { completion(true); return }
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)

        let deadline = Date().addingTimeInterval(timeout)
        func poll() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                if isLocal(url) {
                    completion(true)
                } else if Date() > deadline {
                    completion(false)
                } else {
                    poll()
                }
            }
        }
        poll()
    }

    static func download(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    /// The Finder's "Remove Download": keeps the file in iCloud, frees the disk.
    static func removeDownload(_ url: URL) -> String? {
        do {
            try FileManager.default.evictUbiquitousItem(at: url)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - File types

/// Makes sure a saved file carries the right extension. Quick Look and the
/// assistants' upload fields go by the extension; a photo saved as "Image"
/// shows blank in Quick Look and is refused by the chat.
enum FileTypes {

    /// Recognises common formats from their first bytes.
    static func sniff(_ data: Data) -> String? {
        let b = [UInt8](data.prefix(16))
        func starts(_ sig: [UInt8], at offset: Int = 0) -> Bool {
            b.count >= offset + sig.count && Array(b[offset..<offset + sig.count]) == sig
        }
        if starts([0xFF, 0xD8, 0xFF]) { return "jpg" }
        if starts([0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if starts([0x47, 0x49, 0x46, 0x38]) { return "gif" }
        if starts([0x25, 0x50, 0x44, 0x46]) { return "pdf" }
        if starts([0x52, 0x49, 0x46, 0x46]) && starts([0x57, 0x45, 0x42, 0x50], at: 8) { return "webp" }
        if starts([0x66, 0x74, 0x79, 0x70], at: 4) {                 // ISO media: mp4, mov, heic
            let brand = String(bytes: b.count >= 12 ? b[8..<12] : [], encoding: .ascii) ?? ""
            if brand.hasPrefix("heic") || brand.hasPrefix("heix") || brand.hasPrefix("mif1") { return "heic" }
            if brand.hasPrefix("qt") { return "mov" }
            return "mp4"
        }
        if starts([0x4F, 0x67, 0x67, 0x53]) { return "ogg" }           // WhatsApp voice notes
        if starts([0x50, 0x4B, 0x03, 0x04]) { return "zip" }           // also docx/xlsx/pptx
        if starts([0x1A, 0x45, 0xDF, 0xA3]) { return "webm" }
        return nil
    }

    static func head(of url: URL, count: Int = 16) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: count)) ?? Data()
    }

    static func sniffFile(_ url: URL) -> String? { sniff(head(of: url)) }

    /// The first bytes as hex, for the log when a file won't open.
    static func headerHex(_ url: URL) -> String {
        head(of: url, count: 8).map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    static func ext(forMime mime: String) -> String? {
        guard !mime.isEmpty else { return nil }
        return UTType(mimeType: mime)?.preferredFilenameExtension
    }

    /// True when `name` already ends in an extension the system knows.
    static func hasKnownExtension(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty, ext.count <= 5, !ext.allSatisfy(\.isNumber) else { return false }
        return UTType(filenameExtension: ext) != nil
    }

    /// Renames a finished file that has no usable extension.
    @discardableResult
    static func ensureExtension(_ file: URL, mime: String = "") -> URL {
        guard !hasKnownExtension(file.lastPathComponent) else { return file }
        let head = (try? FileHandle(forReadingFrom: file)).flatMap { handle -> Data? in
            defer { try? handle.close() }
            return try? handle.read(upToCount: 16)
        } ?? Data()
        guard let ext = ext(forMime: mime) ?? sniff(head) else { return file }
        var target = file.appendingPathExtension(ext)
        var index = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = file.deletingLastPathComponent()
                .appendingPathComponent("\(file.lastPathComponent) \(index).\(ext)")
            index += 1
        }
        return (try? FileManager.default.moveItem(at: file, to: target)) != nil ? target : file
    }
}
