import Foundation
import WebKit

/// The filter lists the ad blocker can use, downloaded from their makers and
/// checked for updates the first time the app opens each day.
enum FilterList: String, CaseIterable, Identifiable, Codable {
    case easyList, easyPrivacy, adGuardBase, cookieNotices

    var id: String { rawValue }

    var title: String {
        switch self {
        case .easyList: return "EasyList"
        case .easyPrivacy: return "EasyPrivacy"
        case .adGuardBase: return "AdGuard Base"
        case .cookieNotices: return "AdGuard Cookie Notices"
        }
    }

    var subtitle: String {
        switch self {
        case .easyList: return L("Ads on most sites")
        case .easyPrivacy: return L("Trackers and analytics")
        case .adGuardBase: return L("Extra ads EasyList misses")
        case .cookieNotices: return L("Cookie banners")
        }
    }

    var url: URL {
        switch self {
        case .easyList: return URL(string: "https://easylist.to/easylist/easylist.txt")!
        case .easyPrivacy: return URL(string: "https://easylist.to/easylist/easyprivacy.txt")!
        case .adGuardBase: return URL(string: "https://filters.adtidy.org/extension/safari/filters/2_optimized.txt")!
        case .cookieNotices: return URL(string: "https://filters.adtidy.org/extension/safari/filters/18_optimized.txt")!
        }
    }
}

/// Downloads, converts and keeps the lists on this Mac, in
/// ~/Library/Application Support/iMax IA/Filters.
enum FilterStore {

    static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("iMax IA/Filters", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static func parsedFile(_ list: FilterList) -> URL {
        folder.appendingPathComponent("\(list.rawValue).json")
    }

    static func load(_ list: FilterList) -> ParsedFilters? {
        guard let data = try? Data(contentsOf: parsedFile(list)) else { return nil }
        return try? JSONDecoder().decode(ParsedFilters.self, from: data)
    }

    static func has(_ list: FilterList) -> Bool {
        FileManager.default.fileExists(atPath: parsedFile(list).path)
    }

    static var lastUpdate: Date? {
        get { UserDefaults.standard.object(forKey: "adListsUpdated") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "adListsUpdated") }
    }

    static func needsUpdate(_ lists: Set<FilterList>) -> Bool {
        // Checked the first time the app opens each day.
        guard let last = lastUpdate, Calendar.current.isDateInToday(last) else { return true }
        return lists.contains { !has($0) }
    }

    /// Downloads every list, converts it and checks each selector with WebKit
    /// itself, so one bad line can't break the whole blocker.
    static func update(_ lists: [FilterList], completion: @escaping (_ failed: [FilterList]) -> Void) {
        let group = DispatchGroup()
        var downloaded: [FilterList: String] = [:]
        var failed: [FilterList] = []
        let lock = NSLock()
        for list in lists {
            group.enter()
            var request = URLRequest(url: list.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue("iMax IA", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: request) { data, response, _ in
                defer { group.leave() }
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                lock.lock(); defer { lock.unlock() }
                if ok, let data, let text = String(data: data, encoding: .utf8), text.count > 1000 {
                    downloaded[list] = text
                } else {
                    failed.append(list)
                }
            }.resume()
        }
        group.notify(queue: .global(qos: .utility)) {
            var parsed: [FilterList: ParsedFilters] = [:]
            for (list, text) in downloaded { parsed[list] = AdFilterParser.parse(text) }
            DispatchQueue.main.async {
                validateAndSave(Array(parsed), failed: failed, completion: completion)
            }
        }
    }

    private static func validateAndSave(_ items: [(FilterList, ParsedFilters)], failed: [FilterList],
                                        completion: @escaping ([FilterList]) -> Void) {
        var remaining = items
        guard let (list, filters) = remaining.popLast() else {
            if failed.isEmpty || !items.isEmpty { lastUpdate = Date() }
            completion(failed)
            return
        }
        let siteSelectors = filters.site.flatMap(\.selectors)
        SelectorValidator.shared.validate(filters.generic + siteSelectors) { valid in
            var checked = filters
            checked.generic = filters.generic.filter { valid.contains($0) }
            checked.site = filters.site.compactMap { rule in
                let selectors = rule.selectors.filter { valid.contains($0) }
                return selectors.isEmpty ? nil : ParsedFilters.SiteRule(domains: rule.domains, selectors: selectors)
            }
            if let data = try? JSONEncoder().encode(checked) {
                try? data.write(to: parsedFile(list), options: .atomic)
            }
            validateAndSave(remaining, failed: failed, completion: completion)
        }
    }
}

/// Asks WebKit which selectors it understands, in a hidden page.
final class SelectorValidator: NSObject, WKNavigationDelegate {

    static let shared = SelectorValidator()
    private var webView: WKWebView?
    private var ready = false
    private var waiting: [() -> Void] = []

    func validate(_ selectors: [String], completion: @escaping (Set<String>) -> Void) {
        guard !selectors.isEmpty else { completion([]); return }
        whenReady { [weak self] in
            guard let webView = self?.webView else { completion([]); return }
            let script = """
            const ok = [];
            const probe = document.createDocumentFragment();
            for (const s of selectors) { try { probe.querySelector(s); ok.push(s); } catch (e) {} }
            return ok;
            """
            webView.callAsyncJavaScript(script, arguments: ["selectors": selectors], in: nil, in: .page) { result in
                if case .success(let value) = result, let list = value as? [String] {
                    completion(Set(list))
                } else {
                    completion([])
                }
            }
        }
    }

    private func whenReady(_ work: @escaping () -> Void) {
        if ready { work(); return }
        waiting.append(work)
        guard webView == nil else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.loadHTMLString("<!DOCTYPE html><html><body></body></html>", baseURL: nil)
        webView = view
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        let work = waiting
        waiting = []
        work.forEach { $0() }
    }
}
