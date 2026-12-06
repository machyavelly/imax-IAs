import AppKit
import Combine
import SwiftUI

/// The Favorites of the real Safari, read from its bookmarks file each time the
/// address field opens, so changes made in Safari show up here right away.
/// macOS keeps that file private: it needs Full Disk Access for iMax IA.
enum SafariFavorites {

    enum Result {
        case favorites([Bookmark])
        case needsAccess
        case unavailable
    }

    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Safari/Bookmarks.plist")
    }

    static func read() -> Result {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            // A missing file means Safari was never used; anything else is macOS
            // keeping the file private until Full Disk Access is granted.
            return (error as NSError).code == NSFileReadNoSuchFileError ? .unavailable : .needsAccess
        }
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let children = root["Children"] as? [[String: Any]] else { return .unavailable }

        // Safari's Favorites are the list titled "BookmarksBar".
        guard let bar = children.first(where: { ($0["Title"] as? String) == "BookmarksBar" }) else {
            return .favorites([])
        }
        var found: [Bookmark] = []
        collect(bar, into: &found)
        return .favorites(found)
    }

    private static func collect(_ node: [String: Any], into list: inout [Bookmark]) {
        if (node["WebBookmarkType"] as? String) == "WebBookmarkTypeLeaf" {
            guard let link = node["URLString"] as? String, let url = URL(string: link),
                  url.scheme?.hasPrefix("http") == true else { return }
            let title = (node["URIDictionary"] as? [String: Any])?["title"] as? String
            list.append(Bookmark(title: (title?.isEmpty == false ? title! : (url.host ?? link)), url: url))
            return
        }
        for child in node["Children"] as? [[String: Any]] ?? [] {
            collect(child, into: &list)
        }
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Safari's start panel: the favorites, shown under the address field while it's
/// being edited. Typing narrows them down.
struct FavoritesPanel: View {
    let filter: String
    let open: (URL) -> Void

    @ObservedObject private var bookmarks = BookmarkStore.shared
    @ObservedObject private var favicons = FaviconStore.shared
    @State private var safari: SafariFavorites.Result = .unavailable

    private var items: [Bookmark] {
        var list: [Bookmark] = []
        if case .favorites(let found) = safari { list = found }
        for item in bookmarks.items where !list.contains(where: { $0.url == item.url }) {
            list.append(item)
        }
        let text = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return list }
        return list.filter {
            $0.title.lowercased().contains(text) || $0.url.absoluteString.lowercased().contains(text)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Favorites")
                .font(.headline)
            if items.isEmpty {
                Text(filter.isEmpty ? L("No favorites yet — the star adds the page you're on.")
                                    : L("No favorites match."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 78, maximum: 90), spacing: 10)],
                              spacing: 14) {
                        ForEach(items, id: \.url) { item in
                            Button { open(item.url) } label: { tile(item) }
                                .buttonStyle(.plain)
                                .help(item.title + "\n" + item.url.absoluteString)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
            if case .needsAccess = safari {
                HStack(spacing: 6) {
                    Image(systemName: "lock")
                    Text("To show your Safari favorites, turn on iMax IA in Full Disk Access (click +, choose iMax IA). They appear here as soon as you do.")
                    Button("Open Settings") { SafariFavorites.openFullDiskAccessSettings() }
                        .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: 620)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .padding(.top, 8)
        .onAppear { safari = SafariFavorites.read() }
        // Picks up the permission the moment it is granted — no relaunch needed.
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            if case .needsAccess = safari { safari = SafariFavorites.read() }
        }
    }

    private func tile(_ item: Bookmark) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .controlBackgroundColor))
                if let host = item.url.host, let icon = favicons.icons[host] {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(8)
                } else {
                    Text(String(item.title.prefix(1)).uppercased())
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .onAppear { _ = favicons.icon(for: item) }
                }
            }
            .frame(width: 52, height: 52)
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            Text(item.title)
                .font(.caption)
                .lineLimit(1)
                .frame(maxWidth: 80)
        }
        .contentShape(Rectangle())
    }
}
