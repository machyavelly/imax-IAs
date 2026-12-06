import Foundation
import LocalAuthentication
import Security

/// User names and passwords kept in this Mac's login Keychain — the same place
/// Safari and the Passwords app store theirs, under this app's own service names.
enum KeychainStore {

    private static let prefix = "com.machyavelly.imaxia."

    private static func service(_ id: String) -> String { prefix + id }

    @discardableResult
    static func save(account: String, password: String, id: String) -> Bool {
        delete(id: id)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(id),
            kSecAttrAccount as String: account,
            kSecAttrLabel as String: "iMax IA — \(id)",
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked
        ]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    static func read(id: String) -> (account: String, password: String)? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(id),
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let item = result as? [String: Any],
              let account = item[kSecAttrAccount as String] as? String,
              let data = item[kSecValueData as String] as? Data,
              let password = String(data: data, encoding: .utf8) else { return nil }
        return (account, password)
    }

    static func has(id: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(id),
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(id: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service(id)
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    /// Touch ID (or the Mac's password) before a password leaves the Keychain.
    static func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        guard AutoFill.requireAuth else { completion(true); return }
        let context = LAContext()
        context.localizedCancelTitle = L("Cancel")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            completion(true)   // no Touch ID and no password policy available
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { completion(ok) }
        }
    }
}

/// The JavaScript that fills a sign-in form, plus the two related settings.
enum AutoFill {

    static var automatic: Bool {
        get { UserDefaults.standard.bool(forKey: "autoFillOnLoad") }
        set { UserDefaults.standard.set(newValue, forKey: "autoFillOnLoad") }
    }

    static var requireAuth: Bool {
        get { UserDefaults.standard.bool(forKey: "autoFillRequireAuth") }
        set { UserDefaults.standard.set(newValue, forKey: "autoFillRequireAuth") }
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
    }

    /// True when the page is showing a sign-in form.
    static let hasSignInFormScript = """
    (function() {
      function visible(el) { return !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); }
      return Array.from(document.querySelectorAll('input[type=password]')).some(visible);
    })();
    """

    static func fillScript(user: String, password: String) -> String {
        """
        (function() {
          function visible(el) { return !!(el.offsetWidth || el.offsetHeight || el.getClientRects().length); }
          function setValue(el, value) {
            const proto = el instanceof HTMLTextAreaElement
              ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
            const setter = Object.getOwnPropertyDescriptor(proto, 'value').set;
            setter.call(el, value);
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
          }
          const pw = Array.from(document.querySelectorAll('input[type=password]')).filter(visible)[0];
          const userSelectors = 'input[autocomplete=username], input[type=email], ' +
            'input[name*=user i], input[id*=user i], input[name*=email i], input[id*=email i], input[type=text]';
          const users = Array.from(document.querySelectorAll(userSelectors)).filter(visible);
          let filled = 0;
          if (users.length) { setValue(users[0], "\(escape(user))"); filled++; }
          if (pw) { setValue(pw, "\(escape(password))"); pw.focus(); filled++; }
          return filled;
        })();
        """
    }
}
