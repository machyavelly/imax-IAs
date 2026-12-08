import Foundation
import Security
import WebKit

/// The key WebKit uses to protect what sites keep in IndexedDB (WhatsApp's
/// encryption keys, for one). Left to itself WebKit reads it from its own
/// Keychain item, "iMax IA WebCrypto Master Key", and macOS asks for your
/// password whenever it doesn't recognise the app — the endless pop-up.
///
/// The app hands WebKit the key itself instead, from a Keychain item the app
/// created, which macOS lets it read without asking. The first time, it copies
/// the key from WebKit's old item (one last password prompt), so WhatsApp and
/// the other sites stay signed in.
enum WebCryptoKey {

    private static let service = "com.machyavelly.imaxia.webcrypto"
    private static let account = "master-key"
    private static var cached: Data?

    /// Call once at launch, so the one-time copy happens before any page loads.
    static func prepare() { _ = masterKey() }

    static func masterKey() -> Data {
        if let cached { return cached }
        if let own = readOwn() {
            cached = own
            log("using the app's own key — no Keychain prompt")
            return own
        }
        let key = migrate() ?? generate()
        cached = key
        return key
    }

    private static func readOwn() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, !data.isEmpty else { return nil }
        return data
    }

    /// WebKit's own item stores the key as base64 text.
    private static func migrate() -> Data? {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.machyavelly.imaxia"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "com.apple.WebKit.WebCrypto.master+\(bundleID)",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let stored = result as? Data, !stored.isEmpty else {
            log("no WebKit key to copy (status \(status))")
            return nil
        }
        let key = Data(base64Encoded: stored) ?? stored
        save(key)
        log("copied WebKit's key (\(key.count) bytes) into the app's own item")
        return key
    }

    private static func generate() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let key = Data(bytes)
        save(key)
        log("created a new key")
        return key
    }

    private static func save(_ key: Data) {
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "iMax IA Web Data Key",
            kSecAttrComment as String: "Protects what sites store in iMax IA (IndexedDB).",
            kSecValueData as String: key
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess { log("saving the key failed (status \(status))") }
    }

    private static func log(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        AppLog.append("[\(stamp)] webcrypto: \(line)\n")
    }
}

extension WebViewPool {
    // WebKit asks its navigation delegate for the key before falling back to
    // its own Keychain item. Recent WebKit calls the first; older, the second.
    @objc(_webCryptoMasterKeyForWebView:)
    func webCryptoMasterKey(for webView: WKWebView) -> Data? {
        WebCryptoKey.masterKey()
    }

    @objc(_webCryptoMasterKeyForWebView:completionHandler:)
    func webCryptoMasterKey(for webView: WKWebView, completionHandler: @escaping (Data?) -> Void) {
        completionHandler(WebCryptoKey.masterKey())
    }
}
