import AppKit
import Combine
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Finder tags

/// The Finder's colour tags, read and written the way the Finder does — the
/// seven standard ones, named in the language the Mac uses.
enum FileTags {

    struct Tag: Identifiable, Hashable {
        let name: String
        let color: NSColor
        var id: String { name }
    }

    /// Red, Orange, Yellow, Green, Blue, Purple, Grey — the Finder's order.
    static var standard: [Tag] {
        let names = NSWorkspace.shared.fileLabels
        let colors = NSWorkspace.shared.fileLabelColors
        // fileLabels: 0 none, 1 grey, 2 green, 3 purple, 4 blue, 5 yellow, 6 red, 7 orange.
        let order = [6, 7, 5, 2, 4, 3, 1]
        return order.compactMap { index in
            guard index < names.count, index < colors.count else { return nil }
            return Tag(name: names[index], color: colors[index])
        }
    }

    static func tags(of url: URL) -> [String] {
        (try? url.resourceValues(forKeys: [.tagNamesKey]))?.tagNames ?? []
    }

    static func color(for name: String) -> NSColor {
        standard.first { $0.name == name }?.color ?? .systemGray
    }

    static func toggle(_ name: String, on url: URL) {
        var current = tags(of: url)
        if let index = current.firstIndex(of: name) { current.remove(at: index) } else { current.append(name) }
        try? (url as NSURL).setResourceValue(current, forKey: .tagNamesKey)
    }
}

/// The little coloured dots after a file name, as in the Finder.
struct TagDots: View {
    let tags: [String]

    var body: some View {
        if !tags.isEmpty {
            HStack(spacing: -3) {
                ForEach(tags.prefix(3), id: \.self) { name in
                    Circle()
                        .fill(Color(nsColor: FileTags.color(for: name)))
                        .overlay(Circle().strokeBorder(Color(nsColor: .textBackgroundColor), lineWidth: 1))
                        .frame(width: 9, height: 9)
                }
            }
            .help(tags.joined(separator: ", "))
        }
    }
}

// MARK: - Folder sizes

/// Works out how much each folder holds, in the background, and remembers it
/// until the folder changes — the Finder's "Calculate all sizes".
final class FolderSizes: ObservableObject {

    static let shared = FolderSizes()

    @Published private(set) var sizes: [String: Int64] = [:]
    private var pending: Set<String> = []
    private let queue = DispatchQueue(label: "imax.foldersizes", qos: .utility, attributes: .concurrent)

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "calculateFolderSizes") as? Bool ?? true
    }

    func size(of url: URL, modified: Date) -> Int64? {
        let key = url.path + "|" + String(modified.timeIntervalSince1970)
        if let size = sizes[key] { return size }
        guard !pending.contains(key) else { return nil }
        pending.insert(key)
        queue.async { [weak self] in
            let total = Self.total(of: url)
            DispatchQueue.main.async {
                self?.sizes[key] = total
                self?.pending.remove(key)
            }
        }
        return nil
    }

    private static func total(of folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys,
                                                          options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        return total
    }
}

// MARK: - ZIP

/// Compress and extract with the same tool the Finder uses (ditto), so
/// resource forks and permissions survive.
enum Archiver {

    static func isZip(_ url: URL) -> Bool { url.pathExtension.lowercased() == "zip" }

    static func compress(_ url: URL, completion: @escaping (Result<URL, FileOpError>) -> Void) {
        let target = uniqueURL(url.deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + ".zip"))
        run(["-c", "-k", "--sequesterRsrc", "--keepParent", url.path, target.path], output: target, completion)
    }

    static func extract(_ url: URL, completion: @escaping (Result<URL, FileOpError>) -> Void) {
        let target = uniqueURL(url.deletingPathExtension())
        run(["-x", "-k", url.path, target.path], output: target, completion)
    }

    private static func run(_ arguments: [String], output: URL,
                            _ completion: @escaping (Result<URL, FileOpError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = arguments
            let errors = Pipe()
            process.standardError = errors
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                DispatchQueue.main.async { completion(.failure(FileOpError(message: error.localizedDescription))) }
                return
            }
            let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            DispatchQueue.main.async {
                if process.terminationStatus == 0 {
                    completion(.success(output))
                } else {
                    completion(.failure(FileOpError(message: message.isEmpty ? L("The archive couldn't be made.") : message)))
                }
            }
        }
    }

    /// "Name.zip", then "Name 2.zip", as the Finder names them.
    static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let base = url.deletingPathExtension().lastPathComponent
        var index = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            index += 1
        }
    }
}

// MARK: - Image conversion

enum ImageConverter {

    enum Format: String, CaseIterable, Identifiable {
        case jpeg, png, heic
        var id: String { rawValue }
        var title: String { rawValue == "jpeg" ? "JPEG" : rawValue.uppercased() }
        var ext: String { rawValue == "jpeg" ? "jpg" : rawValue }
        var type: UTType { self == .jpeg ? .jpeg : self == .png ? .png : .heic }
    }

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff",
                                                "gif", "bmp", "webp"]

    static func isImage(_ url: URL) -> Bool { imageExtensions.contains(url.pathExtension.lowercased()) }

    /// Writes a converted copy next to the original. `maxSide` 0 keeps the size.
    static func convert(_ url: URL, to format: Format, maxSide: Int, quality: Double) -> Result<URL, FileOpError> {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return .failure(FileOpError(message: L("This image can't be read.")))
        }
        let image: CGImage?
        if maxSide > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSide
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.longestSide(source)
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        guard let image else { return .failure(FileOpError(message: L("This image can't be read."))) }

        var name = url.deletingPathExtension().lastPathComponent
        if maxSide > 0 { name += " \(image.width)×\(image.height)" }
        let target = Archiver.uniqueURL(url.deletingLastPathComponent()
            .appendingPathComponent(name).appendingPathExtension(format.ext))
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL,
                                                                format.type.identifier as CFString, 1, nil) else {
            return .failure(FileOpError(message: L("This Mac can't write %@ images.", format.title)))
        }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return .failure(FileOpError(message: L("The image couldn't be saved.")))
        }
        return .success(target)
    }

    private static func longestSide(_ source: CGImageSource) -> Int {
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = props?[kCGImagePropertyPixelWidth] as? Int ?? 4096
        let height = props?[kCGImagePropertyPixelHeight] as? Int ?? 4096
        return max(width, height)
    }
}

struct ConvertImageSheet: View {
    let file: URL
    var onDone: (String) -> Void

    @AppStorage("convertFormat") private var formatRaw = ImageConverter.Format.jpeg.rawValue
    @AppStorage("convertMaxSide") private var maxSide = 0
    @AppStorage("convertQuality") private var quality = 0.85
    @Environment(\.dismiss) private var dismiss

    private var format: ImageConverter.Format { ImageConverter.Format(rawValue: formatRaw) ?? .jpeg }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Convert Image").font(.headline)
            Text(file.lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            Form {
                Picker("Format", selection: $formatRaw) {
                    ForEach(ImageConverter.Format.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Picker("Size", selection: $maxSide) {
                    Text("Original size").tag(0)
                    Text("3840 px").tag(3840)
                    Text("2048 px").tag(2048)
                    Text("1280 px").tag(1280)
                    Text("640 px").tag(640)
                }
                if format != .png {
                    HStack {
                        Slider(value: $quality, in: 0.3...1) { Text("Quality") }
                        Text("\(Int(quality * 100))%").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
            }
            Text("A copy is saved next to the original; the original isn't changed.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Convert") {
                    switch ImageConverter.convert(file, to: format, maxSide: maxSide, quality: quality) {
                    case .success(let url): onDone(L("Saved %@.", url.lastPathComponent))
                    case .failure(let error): onDone(error.message)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

// MARK: - Rename several files

struct BatchRenameSheet: View {
    let folder: URL
    let entries: [FileEntry]
    var onDone: (String) -> Void

    enum Mode: String, CaseIterable, Identifiable {
        case replace, add, format, letterCase
        var id: String { rawValue }
        var title: String {
            switch self {
            case .replace: return L("Replace Text")
            case .add: return L("Add Text")
            case .format: return L("Format")
            case .letterCase: return L("Change Case")
            }
        }
    }

    enum Case: String, CaseIterable, Identifiable {
        case lower, upper, title
        var id: String { rawValue }
        var title: String {
            switch self {
            case .lower: return L("lowercase")
            case .upper: return L("UPPERCASE")
            case .title: return L("Title Case")
            }
        }
    }

    @State private var chosen: Set<String> = []
    @State private var mode: Mode = .replace
    @State private var find = ""
    @State private var replacement = ""
    @State private var addText = ""
    @State private var addAfter = true
    @State private var baseName = ""
    @State private var startNumber = 1
    @State private var letterCase: Case = .lower
    @Environment(\.dismiss) private var dismiss

    private var files: [FileEntry] { entries.filter { !$0.isDirectory } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Files").font(.headline)
            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch mode {
                case .replace:
                    HStack {
                        TextField("Find", text: $find)
                        TextField("Replace with", text: $replacement)
                    }
                case .add:
                    HStack {
                        TextField("Text", text: $addText)
                        Picker("", selection: $addAfter) {
                            Text("After name").tag(true)
                            Text("Before name").tag(false)
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                case .format:
                    HStack {
                        TextField("Name", text: $baseName, prompt: Text("Photo"))
                        Stepper(L("Starts at %lld", startNumber), value: $startNumber, in: 0...99999)
                            .fixedSize()
                    }
                case .letterCase:
                    Picker("", selection: $letterCase) {
                        ForEach(Case.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
            .textFieldStyle(.roundedBorder)

            HStack {
                Text(L("%lld of %lld files", chosen.count, files.count)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Select All") { chosen = Set(files.map(\.id)) }.buttonStyle(.link)
                Button("Select None") { chosen = [] }.buttonStyle(.link)
            }

            List(files) { entry in
                HStack {
                    Toggle("", isOn: Binding(
                        get: { chosen.contains(entry.id) },
                        set: { if $0 { chosen.insert(entry.id) } else { chosen.remove(entry.id) } }
                    ))
                    .labelsHidden()
                    Text(entry.name).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let new = preview[entry.id], new != entry.name {
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        Text(new).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(Color.accentColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.callout)
            }
            .frame(height: 260)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Rename") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changes.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 620)
        .onAppear { chosen = Set(files.map(\.id)) }
    }

    /// New names, by entry id, for the chosen files only.
    private var preview: [String: String] {
        var result: [String: String] = [:]
        var number = startNumber
        let width = String(startNumber + max(chosen.count - 1, 0)).count
        for entry in files where chosen.contains(entry.id) {
            let ext = entry.url.pathExtension
            let stem = entry.url.deletingPathExtension().lastPathComponent
            var newStem = stem
            switch mode {
            case .replace:
                if !find.isEmpty { newStem = stem.replacingOccurrences(of: find, with: replacement) }
            case .add:
                newStem = addAfter ? stem + addText : addText + stem
            case .format:
                let base = baseName.trimmingCharacters(in: .whitespaces).isEmpty ? L("File") : baseName
                let digits = String(number)
                newStem = base + " " + String(repeating: "0", count: max(0, width - digits.count)) + digits
                number += 1
            case .letterCase:
                switch letterCase {
                case .lower: newStem = stem.lowercased()
                case .upper: newStem = stem.uppercased()
                case .title: newStem = stem.capitalized
                }
            }
            result[entry.id] = ext.isEmpty ? newStem : newStem + "." + ext
        }
        return result
    }

    private var changes: [(FileEntry, String)] {
        let names = preview
        return files.compactMap { entry in
            guard let new = names[entry.id], new != entry.name,
                  !new.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            return (entry, new)
        }
    }

    private func apply() {
        var renamed = 0
        var failed = 0
        // Two steps through temporary names, so swapping names never collides.
        var staged: [(URL, String)] = []
        for (entry, new) in changes {
            let temp = entry.url.deletingLastPathComponent()
                .appendingPathComponent(".imax-rename-\(UUID().uuidString)")
            do {
                try FileManager.default.moveItem(at: entry.url, to: temp)
                staged.append((temp, new))
            } catch { failed += 1 }
        }
        for (temp, new) in staged {
            let target = Archiver.uniqueURL(temp.deletingLastPathComponent().appendingPathComponent(new))
            do {
                try FileManager.default.moveItem(at: temp, to: target)
                renamed += 1
            } catch { failed += 1 }
        }
        onDone(failed == 0 ? L("Renamed %lld files.", renamed)
                           : L("Renamed %lld files; %lld couldn't be renamed.", renamed, failed))
        dismiss()
    }
}

// MARK: - Recents

/// Files opened in the last 30 days, newest first — the Finder's Recents.
final class RecentFiles: ObservableObject {

    static let path = "::recents"

    @Published private(set) var results: [URL] = []
    @Published private(set) var running = false

    private let query = NSMetadataQuery()
    private var observers: [NSObjectProtocol] = []

    init() {
        query.predicate = NSPredicate(
            format: "kMDItemLastUsedDate >= %@ AND kMDItemContentType != 'public.folder' AND kMDItemContentType != 'com.apple.application-bundle'",
            Date().addingTimeInterval(-30 * 86_400) as NSDate)
        query.searchScopes = [NSMetadataQueryUserHomeScope]
        query.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        query.notificationBatchingInterval = 1
        let center = NotificationCenter.default
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(center.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                self?.collect()
            })
        }
    }

    deinit {
        query.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    func start() {
        guard !query.isStarted else { return }
        running = true
        query.start()
    }

    func stop() { query.stop() }

    private func collect() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        let count = min(query.resultCount, 150)
        var found: [URL] = []
        for index in 0..<count {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !path.contains("/Library/") else { continue }
            found.append(URL(fileURLWithPath: path))
        }
        results = found
        running = false
    }
}

// MARK: - Tabs

/// The folders open as tabs in one Files window, each with its own history.
final class FileTabs: ObservableObject {

    @Published private(set) var browsers: [FolderBrowser]
    @Published var active = 0 { didSet { observeActive() } }
    private var forward: AnyCancellable?

    init(start: URL) {
        browsers = [FolderBrowser(start: start)]
        observeActive()
    }

    var current: FolderBrowser { browsers[min(active, browsers.count - 1)] }

    func open(_ url: URL) {
        browsers.append(FolderBrowser(start: url))
        active = browsers.count - 1
    }

    func close(_ index: Int) {
        guard browsers.count > 1, browsers.indices.contains(index) else { return }
        browsers.remove(at: index)
        active = min(active >= index ? max(active - 1, 0) : active, browsers.count - 1)
    }

    func closeCurrent() { close(active) }

    /// Another place chosen in the sidebar: one tab, there.
    func reset(to url: URL) {
        browsers = [FolderBrowser(start: url)]
        active = 0
    }

    /// The view watches this object; pass the active folder's changes on.
    private func observeActive() {
        forward = current.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }
}

extension Notification.Name {
    static let filesNewTab = Notification.Name("imax.files.newTab")
    static let filesCloseTab = Notification.Name("imax.files.closeTab")
}
