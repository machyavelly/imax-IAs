import Foundation
import SwiftUI

/// Anything the app can show in a web view: an assistant, a cloud drive,
/// a social site or the free-roaming browser.
struct WebTarget: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    var allowedHosts: [String] = []
    var defaultUA: UAPreset = .safari
    /// true = every link stays inside the app (browser, cloud, social).
    var keepAllLinks: Bool = false
    /// Right-click on a photo, video or file offers "Send to AI" (Social tabs).
    var sendsMediaToAI: Bool = false
    /// Offer Save and Send to AI on any right-click, not only on what WebKit
    /// recognises as media — Instagram and X lay invisible layers over photos.
    var mediaEverywhere: Bool = false
    var signInURL: URL? = nil
}

/// A plain web site shown in its own tab (cloud drives, social networks).
struct WebApp: Identifiable, Hashable {
    let id: String
    let name: String
    let symbol: String
    let url: URL
    var hosts: [String] = []

    var isSocial: Bool { WebApp.social.contains { $0.id == id } }

    var target: WebTarget {
        WebTarget(id: id, name: name, url: url,
                  allowedHosts: hosts, defaultUA: id == "gmail" ? .firefox : .safari, keepAllLinks: true,
                  sendsMediaToAI: true,
                  mediaEverywhere: ["instagram", "x"].contains(id),
                  // Gmail shares the Google sign-in with Gemini; this page signs in first.
                  signInURL: id == "gmail"
                      ? URL(string: "https://accounts.google.com/ServiceLogin?service=mail&continue=https://mail.google.com/mail/")
                      : nil)
    }

    /// Drives and sites the user added with "Add Drive" or "Add..", after the built-in ones.
    static var cloud: [WebApp] { builtInCloud + CustomWebApps.load(.cloud) }
    static var social: [WebApp] { builtInSocial + CustomWebApps.load(.social) }

    var isCustom: Bool { id.hasPrefix(CustomWebApps.prefix) }

    static let builtInCloud: [WebApp] = [
        WebApp(id: "gdrive", name: "Google Drive", symbol: "externaldrive.badge.icloud",
               url: URL(string: "https://drive.google.com/drive/my-drive")!,
               hosts: ["google.com", "googleusercontent.com", "gstatic.com"]),
        WebApp(id: "onedrive", name: "OneDrive", symbol: "externaldrive.badge.person.crop",
               // Starts on the sign-in page itself, so OneDrive never has to spawn
               // a pop-up window to authenticate.
               url: URL(string: "https://login.live.com/login.srf?wa=wsignin1%2E0&rpsnv=210&ct=1796414293&rver=7%2E5%2E2146%2E0&wp=MBI%5FSSL&wreply=https%3A%2F%2Fonedrive%2Elive%2Ecom%2F%5Fforms%2Fdefault%2Easpx%3Fapr%3D1&lc=1033&id=250206&guests=1&wsucxt=1&cobrandid=11bd8083%2D87e0%2D41b5%2Dbb78%2D0bc43c8a8e8a&aadredir=1&siwa=1&siwg=1")!,
               hosts: ["onedrive.live.com", "live.com", "login.live.com", "microsoft.com",
                       "microsoftonline.com", "sharepoint.com", "office.com", "msauth.net",
                       "msftauth.net"]),
        WebApp(id: "mega", name: "MEGA", symbol: "externaldrive.badge.wifi",
               url: URL(string: "https://mega.nz/fm")!,
               hosts: ["mega.nz", "mega.io"]),
        WebApp(id: "dropbox", name: "Dropbox", symbol: "shippingbox",
               url: URL(string: "https://www.dropbox.com/home")!,
               hosts: ["dropbox.com", "dropboxstatic.com"])
    ]

    static let builtInSocial: [WebApp] = [
        WebApp(id: "whatsapp", name: "WhatsApp", symbol: "message",
               url: URL(string: "https://web.whatsapp.com/")!,
               hosts: ["whatsapp.com", "whatsapp.net"]),
        WebApp(id: "instagram", name: "Instagram", symbol: "camera",
               url: URL(string: "https://www.instagram.com/")!,
               hosts: ["instagram.com", "cdninstagram.com", "facebook.com"]),
        WebApp(id: "x", name: "X", symbol: "at",
               url: URL(string: "https://x.com/home")!,
               hosts: ["x.com", "twitter.com", "twimg.com"]),
        WebApp(id: "gmail", name: "Gmail", symbol: "envelope",
               url: URL(string: "https://mail.google.com/mail/u/0/")!,
               hosts: ["mail.google.com", "google.com", "googleusercontent.com", "gstatic.com"]),
        WebApp(id: "applemusic", name: "Music", symbol: "music.note",
               url: URL(string: "https://music.apple.com/")!,
               hosts: ["music.apple.com", "apple.com", "mzstatic.com", "itunes.apple.com",
                       "apple.news", "icloud.com"])
    ]

    static func find(_ id: String) -> WebApp? {
        (cloud + social).first { $0.id == id }
    }
}

extension AIService {
    /// The address that starts a fresh conversation.
    var newChatURL: URL {
        switch id {
        case "chatgpt": return URL(string: "https://chatgpt.com/")!
        case "claude":  return URL(string: "https://claude.ai/new")!
        case "gemini":  return URL(string: "https://gemini.google.com/app")!
        case "grok":    return URL(string: "https://grok.com/")!
        default:        return url
        }
    }

    var target: WebTarget {
        WebTarget(id: id, name: name, url: url,
                  allowedHosts: allowedHosts, defaultUA: defaultUA,
                  keepAllLinks: false, signInURL: signInURL)
    }
}

/// The browser section — named Safari in the sidebar, WebKit under the hood.
enum BrowserTab {
    static let homeKey = "browserHome"

    static var home: URL {
        if let saved = UserDefaults.standard.string(forKey: homeKey), let url = URL(string: saved) {
            return url
        }
        return URL(string: "https://www.google.com")!
    }

    static var target: WebTarget {
        WebTarget(id: "browser", name: L("Browser"), url: home,
                  allowedHosts: [], defaultUA: .safari, keepAllLinks: true)
    }

    /// Turns what the user typed into a URL, searching when it isn't one.
    static func resolve(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains(" ") || !trimmed.contains(".") {
            var components = URLComponents(string: "https://www.google.com/search")!
            components.queryItems = [URLQueryItem(name: "q", value: trimmed)]
            return components.url
        }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        return URL(string: "https://" + trimmed)
    }
}

/// Cloud drives and social sites the user added by address, kept in the preferences.
enum CustomWebApps {
    enum Kind: String { case cloud, social }

    static let prefix = "customweb-"

    private static func key(_ kind: Kind) -> String { "custom.\(kind.rawValue)" }

    static func load(_ kind: Kind) -> [WebApp] {
        let saved = UserDefaults.standard.array(forKey: key(kind)) as? [[String: String]] ?? []
        return saved.compactMap { item in
            guard let id = item["id"], let name = item["name"],
                  let link = item["url"], let url = URL(string: link) else { return nil }
            return make(id: id, name: name, url: url, kind: kind)
        }
    }

    static func make(id: String, name: String, url: URL, kind: Kind) -> WebApp {
        let host = (url.host ?? "").lowercased()
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let parts = bare.split(separator: ".")
        let domain = parts.count >= 2 ? parts.suffix(2).joined(separator: ".") : bare
        return WebApp(id: id, name: name,
                      symbol: kind == .cloud ? "externaldrive" : "globe",
                      url: url,
                      hosts: Array(Set([bare, domain].filter { !$0.isEmpty })))
    }

    @discardableResult
    static func add(name: String, url: URL, kind: Kind) -> WebApp {
        var saved = UserDefaults.standard.array(forKey: key(kind)) as? [[String: String]] ?? []
        let id = prefix + UUID().uuidString.prefix(8).lowercased()
        saved.append(["id": id, "name": name, "url": url.absoluteString])
        UserDefaults.standard.set(saved, forKey: key(kind))
        return make(id: id, name: name, url: url, kind: kind)
    }

    static func remove(id: String) {
        for kind in [Kind.cloud, .social] {
            var saved = UserDefaults.standard.array(forKey: key(kind)) as? [[String: String]] ?? []
            saved.removeAll { $0["id"] == id }
            UserDefaults.standard.set(saved, forKey: key(kind))
        }
    }
}
