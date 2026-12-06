import SwiftUI

/// User agent presets. Some sign-in pages (Google in particular) refuse the
/// default WebKit string, so each service can pick the one that works for it.
enum UAPreset: String, CaseIterable, Identifiable {
    case safari, firefox, chrome, chromeWindows, system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .safari: return "Safari"
        case .firefox: return "Firefox"
        case .chrome: return "Chrome"
        case .chromeWindows: return L("Chrome (Windows)")
        case .system: return L("Default (WebKit)")
        }
    }

    var value: String? {
        switch self {
        case .safari:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
                   "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"
        case .firefox:
            // Firefox has no navigator.userAgentData either, so this is the only
            // disguise that stays consistent with what WebKit actually exposes —
            // which is what Google's embedded-webview check looks at.
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 14.7; rv:133.0) " +
                   "Gecko/20100101 Firefox/133.0"
        case .chrome:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
                   "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        case .chromeWindows:
            return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) " +
                   "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        case .system:
            return nil
        }
    }
}

/// One AI service shown in the sidebar.
struct AIService: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    let badge: String              // fallback letter when the icon can't be fetched
    let tintHex: UInt
    let allowedHosts: [String]     // hosts kept inside the app
    let defaultUA: UAPreset
    let creator: String            // shown in the About window's credits
    let signInURL: URL?            // used by the "Sign in" button on a load failure
    /// Added by the user with + Add AI, rather than built in.
    var isCustom: Bool = false

    var tint: Color { Color(hex: tintHex) }

    static func == (a: AIService, b: AIService) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension AIService {
    /// Every assistant in the user's order: the built-in four and any added.
    static var all: [AIService] {
        Ordering.apply(builtIn + CustomAssistants.load(), key: "assistantOrder") { $0.id }
    }

    static let builtIn: [AIService] = [
        AIService(
            id: "chatgpt",
            name: "ChatGPT",
            url: URL(string: "https://chatgpt.com/")!,
            badge: "C",
            tintHex: 0x10A37F,
            allowedHosts: ["chatgpt.com", "openai.com", "oaistatic.com", "oaiusercontent.com"],
            defaultUA: .safari,
            creator: "OpenAI",
            signInURL: URL(string: "https://auth.openai.com/log-in")
        ),
        AIService(
            id: "claude",
            name: "Claude",
            url: URL(string: "https://claude.ai/")!,
            badge: "C",
            tintHex: 0xD97757,
            allowedHosts: ["claude.ai", "anthropic.com"],
            defaultUA: .safari,
            creator: "Anthropic",
            signInURL: URL(string: "https://claude.ai/login")
        ),
        AIService(
            id: "gemini",
            name: "Gemini",
            url: URL(string: "https://gemini.google.com/app")!,
            badge: "G",
            tintHex: 0x4285F4,
            allowedHosts: ["gemini.google.com", "google.com", "gstatic.com",
                           "googleusercontent.com", "googleapis.com", "googlelogo.com"],
            defaultUA: .firefox,    // Google refuses Safari- and Chrome-shaped webviews
            creator: "Google",
            signInURL: URL(string: "https://accounts.google.com/ServiceLogin?continue=https://gemini.google.com/app")
        ),
        AIService(
            id: "grok",
            name: "Grok",
            url: URL(string: "https://grok.com/")!,
            badge: "G",
            tintHex: 0x5B5B66,
            allowedHosts: ["grok.com", "x.ai", "x.com", "twitter.com", "twimg.com"],
            defaultUA: .safari,
            creator: "xAI",
            signInURL: URL(string: "https://accounts.x.ai/sign-in")
        )
    ]

    /// Sign-in / captcha hosts that must stay inside the app for any service.
    static let authHosts: [String] = [
        "accounts.google.com", "appleid.apple.com", "idmsa.apple.com",
        "login.microsoftonline.com", "login.live.com",
        "auth.openai.com", "auth0.openai.com", "accounts.openai.com",
        "accounts.x.ai", "challenges.cloudflare.com", "hcaptcha.com",
        "recaptcha.net", "gstatic.com", "googleapis.com", "cloudflare.com"
    ]

    static func service(id: String?) -> AIService? {
        guard let id else { return nil }
        return all.first { $0.id == id }
    }
}

/// Assistants the user added by address, kept in the preferences.
enum CustomAssistants {
    private static let key = "customAssistants"

    static func load() -> [AIService] {
        let saved = UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? []
        return saved.compactMap { item in
            guard let id = item["id"], let name = item["name"],
                  let link = item["url"], let url = URL(string: link) else { return nil }
            return make(id: id, name: name, url: url)
        }
    }

    static func make(id: String, name: String, url: URL) -> AIService {
        let host = (url.host ?? "").lowercased()
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let parts = bare.split(separator: ".")
        let domain = parts.count >= 2 ? parts.suffix(2).joined(separator: ".") : bare
        return AIService(
            id: id, name: name, url: url,
            badge: String(name.prefix(1)).uppercased(),
            tintHex: 0x8E8E93,
            allowedHosts: Array(Set([bare, domain].filter { !$0.isEmpty })),
            defaultUA: .safari,
            creator: "",
            signInURL: nil,
            isCustom: true
        )
    }

    /// Turns what was typed into an address, adding https:// when it's missing.
    static func address(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        let full = trimmed.lowercased().hasPrefix("http") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), url.host?.contains(".") == true else { return nil }
        return url
    }

    @discardableResult
    static func add(name: String, url: URL) -> AIService {
        var saved = UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? []
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        saved.append(["id": id, "name": name, "url": url.absoluteString])
        UserDefaults.standard.set(saved, forKey: key)
        return make(id: id, name: name, url: url)
    }

    static func remove(id: String) {
        var saved = UserDefaults.standard.array(forKey: key) as? [[String: String]] ?? []
        saved.removeAll { $0["id"] == id }
        UserDefaults.standard.set(saved, forKey: key)
    }
}

/// The order of items inside a sidebar section, set by dragging them.
enum Ordering {
    static func apply<T>(_ items: [T], key: String, id: (T) -> String) -> [T] {
        let order = UserDefaults.standard.stringArray(forKey: key) ?? []
        guard !order.isEmpty else { return items }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return items.enumerated().sorted { a, b in
            let ra = rank[id(a.element)] ?? (order.count + a.offset)
            let rb = rank[id(b.element)] ?? (order.count + b.offset)
            return ra < rb
        }.map(\.element)
    }

    static func move(_ ids: [String], key: String, from offsets: IndexSet, to destination: Int) {
        var list = ids
        list.move(fromOffsets: offsets, toOffset: destination)
        UserDefaults.standard.set(list, forKey: key)
    }
}

extension Color {
    init(hex: UInt) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1
        )
    }
}
