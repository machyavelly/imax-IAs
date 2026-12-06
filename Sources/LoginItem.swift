import AppKit
import ServiceManagement

/// "Open iMax IA when you log in" — the app registers itself as a login item
/// with macOS, which also lists it in System Settings › General › Login Items.
final class LoginItem: ObservableObject {

    static let shared = LoginItem()

    @Published private(set) var needsApproval = false

    var enabled: Bool {
        get { SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval }
        set {
            do {
                if newValue {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                ServiceStore.shared.notify(L("Couldn't change the login item: %@", error.localizedDescription))
            }
            refresh()
        }
    }

    private init() { refresh() }

    func refresh() {
        objectWillChange.send()
        needsApproval = SMAppService.mainApp.status == .requiresApproval
    }

    static func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
