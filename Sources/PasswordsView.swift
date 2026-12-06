import SwiftUI
import AppKit

/// Every tab that can hold a sign-in.
private struct FillTarget: Identifiable, Hashable {
    let id: String
    let name: String

    static let all: [FillTarget] =
        AIService.all.map { FillTarget(id: $0.id, name: $0.name) } +
        (WebApp.cloud + WebApp.social).map { FillTarget(id: $0.id, name: $0.name) } +
        [FillTarget(id: "browser", name: L("Browser"))]
}

struct PasswordsView: View {
    @ObservedObject private var store = ServiceStore.shared

    @State private var targetID = AIService.all.first?.id ?? "chatgpt"
    @State private var account = ""
    @State private var password = ""
    @State private var message = ""
    @State private var saved: Set<String> = []
    @State private var autoFill = AutoFill.automatic
    @State private var requireAuth = AutoFill.requireAuth

    var body: some View {
        Form {
            Section("Saved sign-ins") {
                Picker("Service", selection: $targetID) {
                    ForEach(FillTarget.all) { target in
                        Text(saved.contains(target.id) ? "\(target.name)  ✓" : target.name)
                            .tag(target.id)
                    }
                }
                .onChange(of: targetID) { _ in loadFields() }

                TextField("User name or e-mail", text: $account)
                SecureField("Password", text: $password)

                HStack {
                    Button("Save to Keychain") { save() }
                        .disabled(account.isEmpty || password.isEmpty)
                    Button("Remove") { remove() }
                        .disabled(!saved.contains(targetID))
                    Spacer()
                    Button("Fill Now") {
                        WebViewPool.shared.fillCredentials(in: targetID) { ok in
                            message = ok ? L("Filled into %@.", nameFor(targetID))
                                         : L("Nothing to fill — open that tab's sign-in page first.")
                        }
                    }
                    .disabled(!saved.contains(targetID))
                }

                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("Behaviour") {
                Toggle("Fill automatically when a sign-in page appears", isOn: $autoFill)
                    .onChange(of: autoFill) { AutoFill.automatic = $0 }
                Toggle("Ask for Touch ID or my Mac password before filling", isOn: $requireAuth)
                    .onChange(of: requireAuth) { AutoFill.requireAuth = $0 }
                Text("⌥⌘P fills the current tab at any time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("macOS Passwords") {
                HStack {
                    Text("Passwords saved in Safari live in the Passwords app, which other apps can't read directly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Passwords") {
                        NSWorkspace.shared.open(
                            URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension")!
                        )
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            refreshSaved()
            loadFields()
        }
    }

    private func nameFor(_ id: String) -> String {
        FillTarget.all.first { $0.id == id }?.name ?? id
    }

    private func refreshSaved() {
        saved = Set(FillTarget.all.map(\.id).filter { KeychainStore.has(id: $0) })
    }

    private func loadFields() {
        message = ""
        password = ""
        account = KeychainStore.read(id: targetID)?.account ?? ""
        if KeychainStore.has(id: targetID) { password = "" }
    }

    private func save() {
        let ok = KeychainStore.save(account: account, password: password, id: targetID)
        message = ok ? L("Saved to the login Keychain.") : L("The Keychain refused to save it.")
        password = ""
        refreshSaved()
    }

    private func remove() {
        KeychainStore.delete(id: targetID)
        account = ""
        password = ""
        message = L("Removed from the Keychain.")
        refreshSaved()
    }
}
