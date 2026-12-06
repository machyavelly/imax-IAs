import Foundation
import WebKit

/// Keeps the app's caches under a limit (1 GB by default), emptying the least
/// valuable parts first. It never touches cookies, local storage or site
/// databases — clearing those would sign you out of WhatsApp and the rest.
final class CacheManager: ObservableObject {

    static let shared = CacheManager()

    /// Bytes currently used by caches that can be emptied.
    @Published private(set) var cacheBytes: Int64 = 0
    /// Bytes used by signed-in site data (kept, shown for information).
    @Published private(set) var siteDataBytes: Int64 = 0
    @Published private(set) var lastTrim: Date?

    private var timer: Timer?
    private let queue = DispatchQueue(label: "imax.cache", qos: .utility)

    var limitBytes: Int64 {
        let mb = UserDefaults.standard.integer(forKey: "cacheLimitMB")
        return Int64(mb > 0 ? mb : 1024) * 1024 * 1024
    }

    func setLimit(megabytes: Int) {
        UserDefaults.standard.set(megabytes, forKey: "cacheLimitMB")
        check()
    }

    func start() {
        check()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20 * 60, repeats: true) { [weak self] _ in
            self?.check()
        }
    }

    // MARK: - Where things live

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private var bundleID: String { Bundle.main.bundleIdentifier ?? "com.machyavelly.imaxia" }

    /// WebKit's HTTP cache and the app's own thumbnails, favicons and shared files.
    private var cacheFolders: [URL] {
        [
            home.appendingPathComponent("Library/Caches/\(bundleID)"),
            home.appendingPathComponent("Library/Caches/iMax IA")
        ]
    }

    /// Site data: storage, databases, service workers. Measured, never trimmed.
    private var siteDataFolders: [URL] {
        [home.appendingPathComponent("Library/WebKit/\(bundleID)")]
    }

    // MARK: - Measuring and trimming

    func check() {
        queue.async { [weak self] in
            guard let self else { return }
            let caches = self.size(of: self.cacheFolders)
            let site = self.size(of: self.siteDataFolders)
            DispatchQueue.main.async {
                self.cacheBytes = caches
                self.siteDataBytes = site
                if caches > self.limitBytes { self.trim() }
            }
        }
    }

    /// Empties in order of least loss: shared files and old thumbnails, then
    /// WebKit's caches for sites not used lately, then every cache.
    func trim(everything: Bool = false) {
        // 1. Our own leftovers.
        queue.async { [weak self] in
            guard let self else { return }
            let ours = self.home.appendingPathComponent("Library/Caches/iMax IA")
            self.removeFiles(in: ours.appendingPathComponent("Shared"), olderThan: everything ? 0 : 24 * 3600)
            self.removeFiles(in: ours.appendingPathComponent("favicons"), olderThan: everything ? 0 : 30 * 24 * 3600)

            DispatchQueue.main.async {
                self.trimWebKit(everything: everything)
            }
        }
    }

    private func trimWebKit(everything: Bool) {
        let store = WKWebsiteDataStore.default()
        let cacheTypes: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeFetchCache,
            WKWebsiteDataTypeOfflineWebApplicationCache
        ]

        if everything {
            store.removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) { [weak self] in
                self?.finishTrim()
            }
            return
        }

        // 2. Caches of sites whose tab isn't loaded right now — used least.
        let loadedHosts = Set(WebViewPool.shared.loadedIDs.compactMap { id -> String? in
            WebViewPool.shared.existingWebView(for: id)?.url?.host
        })
        store.fetchDataRecords(ofTypes: cacheTypes) { [weak self] records in
            let idle = records.filter { record in
                !loadedHosts.contains { $0 == record.displayName || $0.hasSuffix("." + record.displayName) }
            }
            store.removeData(ofTypes: cacheTypes, for: idle) {
                guard let self else { return }
                // 3. Still over the limit: every cache, including the open tabs'.
                self.queue.async {
                    let now = self.size(of: self.cacheFolders)
                    DispatchQueue.main.async {
                        if now > self.limitBytes {
                            store.removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
                                self.finishTrim()
                            }
                        } else {
                            self.finishTrim()
                        }
                    }
                }
            }
        }
    }

    private func finishTrim() {
        lastTrim = Date()
        queue.async { [weak self] in
            guard let self else { return }
            let caches = self.size(of: self.cacheFolders)
            let site = self.size(of: self.siteDataFolders)
            DispatchQueue.main.async {
                self.cacheBytes = caches
                self.siteDataBytes = site
            }
        }
    }

    private func removeFiles(in folder: URL, olderThan age: TimeInterval) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentAccessDateKey, .contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-age)
        for item in items {
            let values = try? item.resourceValues(forKeys: [.contentAccessDateKey, .contentModificationDateKey])
            let used = values?.contentAccessDate ?? values?.contentModificationDate ?? .distantPast
            if age == 0 || used < cutoff { try? fm.removeItem(at: item) }
        }
    }

    private func size(of folders: [URL]) -> Int64 {
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        for folder in folders {
            guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { continue }
            for case let file as URL in walker {
                let values = try? file.resourceValues(forKeys: Set(keys))
                if values?.isRegularFile == true {
                    total += Int64(values?.totalFileAllocatedSize ?? 0)
                }
            }
        }
        return total
    }
}
