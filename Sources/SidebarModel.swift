import AppKit
import SwiftUI

// MARK: - Sections

enum SidebarSection: String, CaseIterable, Identifiable, Codable {
    case assistants, pin, locations, cloud, browser, social

    var id: String { rawValue }

    var title: String {
        switch self {
        case .assistants: return L("iMax AI's")
        case .pin:        return L("Pin")
        case .locations:  return L("Files")
        case .cloud:      return L("Clouds")
        case .browser:    return L("Browser")
        case .social:     return L("Social")
        }
    }

    var symbol: String {
        switch self {
        case .assistants: return "sparkles"
        case .pin:        return "pin"
        case .locations:  return "folder"
        case .cloud:      return "icloud"
        case .browser:    return "globe"
        case .social:     return "bubble.left.and.bubble.right"
        }
    }

    static let defaultOrder: [SidebarSection] = [.assistants, .pin, .locations, .cloud, .browser, .social]

    static func load() -> [SidebarSection] {
        let saved = UserDefaults.standard.stringArray(forKey: "sectionOrder") ?? []
        var order = saved.compactMap { SidebarSection(rawValue: $0) }
        for section in defaultOrder where !order.contains(section) { order.append(section) }
        return order
    }

    static func save(_ order: [SidebarSection]) {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: "sectionOrder")
    }
}

// MARK: - What the sidebar can select

enum SidebarItem: Hashable {
    case assistant(String)   // service id
    case pin(UUID)
    case location(String)    // folder path
    case cloud(String)       // WebApp id
    case social(String)      // WebApp id
    case browser(String)     // BrowserProfile raw value: "safari" or "chrome"
}

// MARK: - Pinned chats

struct PinnedChat: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var serviceID: String
    var title: String
    var url: URL
    var added: Date = Date()

    var service: AIService? { AIService.service(id: serviceID) }
}

/// Pinned chats, stored as JSON in the app's Application Support folder.
final class PinStore: ObservableObject {

    static let shared = PinStore()

    @Published private(set) var pins: [PinnedChat] = []

    private let fileURL: URL

    private init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iMax IA", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("pins.json")
        load()
    }

    var folder: URL { fileURL.deletingLastPathComponent() }

    func pin(_ chat: PinnedChat) {
        if let index = pins.firstIndex(where: { $0.url == chat.url }) {
            pins[index].title = chat.title
        } else {
            pins.append(chat)
        }
        save()
    }

    func isPinned(url: URL?) -> Bool {
        guard let url else { return false }
        return pins.contains { $0.url == url }
    }

    func remove(id: UUID) {
        pins.removeAll { $0.id == id }
        save()
    }

    func remove(url: URL) {
        pins.removeAll { $0.url == url }
        save()
    }

    func rename(id: UUID, to title: String) {
        guard let index = pins.firstIndex(where: { $0.id == id }) else { return }
        pins[index].title = title
        save()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        pins.move(fromOffsets: offsets, toOffset: destination)
        save()
    }

    func chat(id: UUID) -> PinnedChat? { pins.first { $0.id == id } }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PinnedChat].self, from: data) else { return }
        pins = decoded
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(pins) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Local folders

struct LocationItem: Identifiable, Hashable {
    var id: String { path }
    let name: String
    let path: String
    let symbol: String

    var url: URL { URL(fileURLWithPath: path) }

    /// Starts at the computer's root, where the disks live, then the usual folders.
    static func defaults() -> [LocationItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var items: [LocationItem] = [
            LocationItem(name: L("Recents"), path: RecentFiles.path, symbol: "clock"),
            LocationItem(name: L("Computer"), path: "/", symbol: "internaldrive")
        ]
        let iCloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        if FileManager.default.fileExists(atPath: iCloud) {
            items.append(LocationItem(name: "iCloud", path: iCloud, symbol: "icloud"))
        }
        let candidates: [(String, String, String)] = [
            (L("Home"), home, "house"),
            (L("Desktop"), home + "/Desktop", "menubar.dock.rectangle"),
            (L("Documents"), home + "/Documents", "doc"),
            (L("Downloads"), home + "/Downloads", "arrow.down.circle"),
            (L("Pictures"), home + "/Pictures", "photo")
        ]
        items += candidates
            .filter { FileManager.default.fileExists(atPath: $0.1) }
            .map { LocationItem(name: $0.0, path: $0.1, symbol: $0.2) }
        return items
    }
}

// MARK: - Items removed from the sidebar

/// One item of a sidebar section, for the lists that put removed items back.
struct SidebarEntry: Identifiable, Hashable {
    let id: String
    let name: String
}

/// Items the user removed from the sidebar, per section. Removing only hides the
/// item: it can be put back from the section's right-click menu or Settings › Sidebar.
enum SidebarVisibility {
    private static func key(_ section: SidebarSection) -> String { "hiddenItems.\(section.rawValue)" }

    static func hidden(in section: SidebarSection) -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: key(section)) ?? [])
    }

    static func setHidden(_ ids: Set<String>, in section: SidebarSection) {
        UserDefaults.standard.set(ids.sorted(), forKey: key(section))
    }
}
