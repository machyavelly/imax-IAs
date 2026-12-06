import AppKit
import Foundation
import SwiftUI

/// The two browsers of the Browser section: Safari, and Chrome — the same
/// WebKit engine presenting itself to sites as Chrome on Windows.
enum BrowserProfile: String, CaseIterable, Identifiable {
    case safari, chrome

    var id: String { rawValue }

    var name: String { self == .safari ? "Safari" : "Chrome" }

    var symbol: String { self == .safari ? "safari" : "globe" }

    var userAgent: UAPreset { self == .safari ? .safari : .chromeWindows }

    /// Every tab id starts with "browser", so the rest of the app treats both alike.
    var prefix: String { self == .safari ? "browser-" : "browser-chrome-" }

    static func of(targetID: String?) -> BrowserProfile? {
        guard let targetID, targetID.hasPrefix("browser") else { return nil }
        return targetID.hasPrefix(BrowserProfile.chrome.prefix) ? .chrome : .safari
    }
}

/// One tab of the Browser section.
struct BrowserTabItem: Identifiable, Hashable {
    let id: UUID
    var startURL: URL
    var profile: BrowserProfile = .safari

    var targetID: String { profile.prefix + String(id.uuidString.lowercased().prefix(8)) }

    var target: WebTarget {
        WebTarget(id: targetID, name: profile.name, url: startURL,
                  allowedHosts: [], defaultUA: profile.userAgent, keepAllLinks: true)
    }
}

/// The open tabs of one browser, ⌘T and ⌘W.
final class BrowserTabs: ObservableObject {

    static let safari = BrowserTabs(profile: .safari)
    static let chrome = BrowserTabs(profile: .chrome)

    static func of(_ profile: BrowserProfile) -> BrowserTabs {
        profile == .safari ? safari : chrome
    }

    /// The browser on screen, or the last one used.
    static var shared: BrowserTabs { of(lastUsed) }

    static var lastUsed: BrowserProfile {
        if case .browser(let name) = ServiceStore.shared.selection,
           let profile = BrowserProfile(rawValue: name) { return profile }
        return BrowserProfile(rawValue: UserDefaults.standard.string(forKey: "lastBrowser") ?? "") ?? .safari
    }

    let profile: BrowserProfile
    @Published private(set) var tabs: [BrowserTabItem]
    @Published var selected: UUID

    private init(profile: BrowserProfile) {
        self.profile = profile
        let first = BrowserTabItem(id: UUID(), startURL: BrowserTab.home, profile: profile)
        tabs = [first]
        selected = first.id
    }

    var current: BrowserTabItem? { tabs.first { $0.id == selected } }

    @discardableResult
    func newTab(url: URL? = nil, select: Bool = true) -> BrowserTabItem {
        let tab = BrowserTabItem(id: UUID(), startURL: url ?? BrowserTab.home, profile: profile)
        if let index = tabs.firstIndex(where: { $0.id == selected }) {
            tabs.insert(tab, at: index + 1)        // next to the tab it came from
        } else {
            tabs.append(tab)
        }
        if select { selected = tab.id }
        return tab
    }

    /// Opens a link in the Browser section — from any tab in the app. Links from
    /// a Chrome tab stay in Chrome; everything else goes to the last browser used.
    static func open(_ url: URL, select: Bool = true, from targetID: String? = nil) {
        DispatchQueue.main.async {
            let profile = BrowserProfile.of(targetID: targetID) ?? lastUsed
            of(profile).newTab(url: url, select: select)
            if select { ServiceStore.shared.selection = .browser(profile.rawValue) }
        }
    }

    func close(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        WebViewPool.shared.unload(tabs[index].targetID)
        tabs.remove(at: index)
        if tabs.isEmpty {
            newTab()
        } else if selected == id {
            selected = tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeCurrent() { close(selected) }

    func move(from offsets: IndexSet, to destination: Int) {
        tabs.move(fromOffsets: offsets, toOffset: destination)
    }

    func title(for tab: BrowserTabItem) -> String {
        if let title = WebViewPool.shared.titles[tab.targetID], !title.isEmpty { return title }
        if let host = WebViewPool.shared.urls[tab.targetID]?.host { return host }
        return L("New Tab")
    }
}

/// The buttons of the browser toolbar, in an order the user can change.
enum BrowserControl: String, CaseIterable, Identifiable, Codable {
    case back, forward, reload, home, address, bookmark, bookmarks, newTab, share, menu

    var id: String { rawValue }

    var title: String {
        switch self {
        case .back:    return L("Back")
        case .forward: return L("Forward")
        case .reload:  return L("Reload")
        case .home:    return L("Home")
        case .address: return L("Address and search field")
        case .bookmark:  return L("Add bookmark")
        case .bookmarks: return L("Show bookmarks")
        case .newTab:  return L("New tab")
        case .share:   return L("Open in Safari")
        case .menu:    return L("More")
        }
    }

    var symbol: String {
        switch self {
        case .back:    return "chevron.left"
        case .forward: return "chevron.right"
        case .reload:  return "arrow.clockwise"
        case .home:    return "house"
        case .address: return "magnifyingglass"
        case .bookmark:  return "star"
        case .bookmarks: return "book"
        case .newTab:  return "plus"
        case .share:   return "safari"
        case .menu:    return "ellipsis.circle"
        }
    }

    static let defaultOrder: [BrowserControl] = [
        .back, .forward, .reload, .address, .bookmark, .bookmarks, .newTab, .home, .share, .menu
    ]

    static func load() -> [BrowserControl] {
        let saved = UserDefaults.standard.stringArray(forKey: "browserControls") ?? []
        var order = saved.compactMap { BrowserControl(rawValue: $0) }
        for control in defaultOrder where !order.contains(control) { order.append(control) }
        return order
    }

    static func save(_ order: [BrowserControl]) {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: "browserControls")
    }
}
