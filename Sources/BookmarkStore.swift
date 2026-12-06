import AppKit
import Foundation
import WebKit

struct Bookmark: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var url: URL
    var added: Date = Date()
    /// The page's own icon, captured when it was bookmarked.
    var iconURL: URL? = nil
}

/// How the bookmarks bar draws each bookmark.
enum BookmarkStyle: String, CaseIterable, Identifiable {
    case iconAndName, nameOnly, iconOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconAndName: return L("Icon and name")
        case .nameOnly:    return L("Name only")
        case .iconOnly:    return L("Icon only")
        }
    }
}

/// Bookmarks of the Safari section, stored as JSON next to the pins and
/// exchangeable with real browsers through the usual bookmarks HTML file.
final class BookmarkStore: ObservableObject {

    static let shared = BookmarkStore()

    @Published private(set) var items: [Bookmark] = []

    private let fileURL: URL

    private init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iMax IA", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("bookmarks.json")
        load()
    }

    var folder: URL { fileURL.deletingLastPathComponent() }

    func contains(_ url: URL?) -> Bool {
        guard let url else { return false }
        return items.contains { $0.url == url }
    }

    func add(title: String, url: URL, iconURL: URL? = nil) {
        guard !contains(url) else { return }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        items.append(Bookmark(title: name.isEmpty ? (url.host ?? url.absoluteString) : name,
                              url: url, iconURL: iconURL))
        save()
    }

    /// Bookmarks the page open in a browser tab, asking the page for its icon.
    func addPage(in targetID: String) {
        let pool = WebViewPool.shared
        guard let url = pool.urls[targetID] else { return }
        let title = pool.titles[targetID] ?? (url.host ?? url.absoluteString)
        guard let webView = pool.existingWebView(for: targetID) else {
            add(title: title, url: url)
            return
        }
        let script = """
        (function () {
          var link = document.querySelector('link[rel="apple-touch-icon"]')
                  || document.querySelector('link[rel~="icon"]')
                  || document.querySelector('link[rel="shortcut icon"]');
          return link ? link.href : null;
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            let icon = (result as? String).flatMap(URL.init(string:))
            DispatchQueue.main.async {
                self?.add(title: title, url: url, iconURL: icon)
            }
        }
    }

    func togglePage(in targetID: String) {
        guard let url = WebViewPool.shared.urls[targetID] else { return }
        if contains(url) { remove(url: url) } else { addPage(in: targetID) }
    }

    func remove(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func remove(url: URL) {
        items.removeAll { $0.url == url }
        save()
    }

    func rename(id: UUID, to title: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].title = title
        save()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        items.move(fromOffsets: offsets, toOffset: destination)
        save()
    }

    func move(_ id: UUID, by delta: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard items.indices.contains(target) else { return }
        items.swapAt(index, target)
        save()
    }

    // MARK: - Import and export

    /// The Netscape bookmarks format every browser reads and writes.
    func exportHTML() -> String {
        var lines = [
            "<!DOCTYPE NETSCAPE-Bookmark-file-1>",
            "<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">",
            "<TITLE>Bookmarks</TITLE>",
            "<H1>Bookmarks</H1>",
            "<DL><p>"
        ]
        for item in items {
            let stamp = Int(item.added.timeIntervalSince1970)
            lines.append("    <DT><A HREF=\"\(escape(item.url.absoluteString))\" ADD_DATE=\"\(stamp)\">\(escape(item.title))</A>")
        }
        lines.append("</DL><p>")
        return lines.joined(separator: "\n") + "\n"
    }

    @discardableResult
    func export(to url: URL) -> Bool {
        if url.pathExtension.lowercased() == "json" {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(items) else { return false }
            return (try? data.write(to: url, options: .atomic)) != nil
        }
        return (try? Data(exportHTML().utf8).write(to: url, options: .atomic)) != nil
    }

    /// Accepts the HTML a browser exports, or a JSON file this app wrote.
    @discardableResult
    func importBookmarks(from url: URL) -> Int {
        guard let data = try? Data(contentsOf: url) else { return 0 }

        if url.pathExtension.lowercased() == "json",
           let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) {
            var added = 0
            for item in decoded where !contains(item.url) {
                items.append(item)
                added += 1
            }
            save()
            return added
        }

        guard let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) else { return 0 }
        return importHTML(html)
    }

    private func importHTML(_ html: String) -> Int {
        let pattern = "<A[^>]*HREF=\"([^\"]+)\"[^>]*>(.*?)</A>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return 0
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        var added = 0

        regex.enumerateMatches(in: html, options: [], range: range) { match, _, _ in
            guard let match,
                  let linkRange = Range(match.range(at: 1), in: html),
                  let titleRange = Range(match.range(at: 2), in: html) else { return }
            let link = unescape(String(html[linkRange]))
            guard let url = URL(string: link), url.scheme?.hasPrefix("http") == true,
                  !contains(url) else { return }
            let title = unescape(String(html[titleRange]))
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            items.append(Bookmark(title: title.isEmpty ? (url.host ?? link) : title, url: url))
            added += 1
        }

        if added > 0 { save() }
        return added
    }

    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private func unescape(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Panels

    func exportWithPanel(completion: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "iMax IA Bookmarks.html"
        panel.allowedContentTypes = []
        panel.message = L("Save as .html for other browsers, or .json to keep every field.")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let ok = self.export(to: url)
            completion(ok ? L("Exported %lld bookmarks.", self.items.count) : L("Couldn't write that file."))
        }
    }

    func importWithPanel(completion: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = L("Choose a bookmarks file exported from a browser (.html) or from this app (.json).")
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let count = self.importBookmarks(from: url)
            completion(count > 0 ? L("Imported %lld bookmarks.", count) : L("No new bookmarks in that file."))
        }
    }

    // MARK: - Storage

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) else { return }
        items = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}


/// Site icons for the bookmarks bar, cached on disk by host.
final class FaviconStore: ObservableObject {

    static let shared = FaviconStore()

    @Published private(set) var icons: [String: NSImage] = [:]
    private var pending: Set<String> = []
    private let folder: URL

    private init() {
        folder = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iMax IA/favicons", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func icon(for bookmark: Bookmark) -> NSImage? {
        guard let host = bookmark.url.host else { return nil }
        if let image = icons[host] { return image }
        guard !pending.contains(host) else { return nil }
        pending.insert(host)

        let file = folder.appendingPathComponent(host + ".png")
        if let data = try? Data(contentsOf: file), let image = NSImage(data: data) {
            DispatchQueue.main.async { self.icons[host] = image }
            return nil
        }

        var candidates: [URL] = []
        if let own = bookmark.iconURL { candidates.append(own) }
        if let scheme = bookmark.url.scheme {
            candidates.append(URL(string: "\(scheme)://\(host)/apple-touch-icon.png")!)
            candidates.append(URL(string: "\(scheme)://\(host)/favicon.ico")!)
        }
        fetch(candidates, host: host, file: file)
        return nil
    }

    private func fetch(_ candidates: [URL], host: String, file: URL) {
        guard let first = candidates.first else { return }
        var request = URLRequest(url: first)
        request.timeoutInterval = 8
        URLSession.shared.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status < 400, let data, let image = NSImage(data: data), image.size.width > 0 {
                if let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: file)
                }
                DispatchQueue.main.async { self.icons[host] = image }
            } else {
                self.fetch(Array(candidates.dropFirst()), host: host, file: file)
            }
        }.resume()
    }
}
