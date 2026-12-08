import SwiftUI
import AppKit

@main
struct iMaxIAApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var store = ServiceStore.shared

    init() {
        AppLog.installExceptionHandler()
        ServiceStore.shared.applyAppearance()
        _ = AdBlocker.shared               // compiles the ad-blocking rules
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            WebViewPool.shared.startKeepAliveTabs()
            CacheManager.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup("iMax IA") {
            ContentView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                OpenWindowButton(title: "About iMax IA", windowID: "about")
            }

            CommandGroup(replacing: .help) {
                OpenWindowButton(title: "iMax IA Help", windowID: "help", shortcut: "?")
            }

            CommandGroup(after: .textEditing) {
                Button("Find…") {
                    if case .browser = store.selection { store.showFindBar = true }
                }
                .keyboardShortcut("f", modifiers: .command)
                Button("Find Next") { store.find() }
                    .keyboardShortcut("g", modifiers: .command)
                Button("Find Previous") { store.find(backwards: true) }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
            }

            CommandGroup(after: .toolbar) {
                Button("Actual Size") { store.zoom(by: nil) }
                    .keyboardShortcut("0", modifiers: .command)
                Button("Zoom In") { store.zoom(by: 0.1) }
                    .keyboardShortcut("=", modifiers: .command)
                Button("Zoom Out") { store.zoom(by: -0.1) }
                    .keyboardShortcut("-", modifiers: .command)
                Divider()
                Button("Open Location…") {
                    store.selection = .browser(BrowserTabs.lastUsed.rawValue)
                    store.addressFocusRequest += 1
                }
                .keyboardShortcut("l", modifiers: .command)
                Divider()
                Button("Hide Toolbar") {
                    guard let toolbar = NSApp.keyWindow?.toolbar else { return }
                    toolbar.isVisible.toggle()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
            }

            CommandGroup(replacing: .newItem) {
                Button("New Tab") {
                    if case .location = ServiceStore.shared.selection {
                        NotificationCenter.default.post(name: .filesNewTab, object: nil)
                        return
                    }
                    let tabs = BrowserTabs.shared
                    ServiceStore.shared.selection = .browser(tabs.profile.rawValue)
                    tabs.newTab()
                }
                .keyboardShortcut("t", modifiers: .command)

                Button("Close Tab") {
                    if case .browser = ServiceStore.shared.selection {
                        BrowserTabs.shared.closeCurrent()
                    } else if case .location = ServiceStore.shared.selection {
                        NotificationCenter.default.post(name: .filesCloseTab, object: nil)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w", modifiers: .command)
            }

            CommandGroup(after: .sidebar) {
                Divider()
                ForEach(Array(AIService.all.prefix(9).enumerated()), id: \.element.id) { index, service in
                    Button(service.name) { store.select(index: index) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Reload") {
                    if let id = store.activeServiceID {
                        WebViewPool.shared.existingWebView(for: id)?.reloadFromOrigin()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Pin Chat or Bookmark Page") {
                    if case .browser = store.selection {
                        if let id = BrowserTabs.shared.current?.targetID {
                            BookmarkStore.shared.togglePage(in: id)
                        }
                    } else if store.currentChatIsPinned {
                        store.unpinCurrentChat()
                    } else {
                        store.pinCurrentChat()
                    }
                }
                .keyboardShortcut("d", modifiers: .command)

                Button("Import Bookmarks…") { BookmarkStore.shared.importWithPanel { _ in } }
                Button("Export Bookmarks…") { BookmarkStore.shared.exportWithPanel { _ in } }

                Button("Add Folder to Files…") { store.addLocation() }

                Button("Quick Look") { FileSelection.shared.quickLook() }
                    .keyboardShortcut("y", modifiers: .command)

                Menu("Send Selected File to") {
                    ForEach(Array(AIService.all.prefix(9).enumerated()), id: \.element.id) { index, service in
                        Button(service.name) { FileSelection.shared.send(toAssistantAt: index) }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .control)
                    }
                }

                Menu("Send Selected Text to") {
                    ForEach(AIService.all) { service in
                        Button(service.name) {
                            PageSharing.sendSelection(from: PageSharing.currentTargetID, to: service)
                        }
                    }
                }

                Divider()
                Button("Fill Saved Password") {
                    if let id = store.activeFillTargetID {
                        WebViewPool.shared.fillCredentials(in: id)
                    }
                }
                .keyboardShortcut("p", modifiers: [.command, .option])

                Button("Open the Passwords App") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Passwords-Settings.extension")!)
                }

                Divider()
                Button("Unload Current Assistant") {
                    if let id = store.activeServiceID { WebViewPool.shared.unload(id) }
                }
                .keyboardShortcut("w", modifiers: [.command, .shift])

                Button("Unload All But Current") {
                    WebViewPool.shared.unloadAll(except: store.activeServiceID)
                }
            }
        }

        Window("About iMax IA", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window("What's New", id: "whatsnew") {
            WhatsNewView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Window("iMax IA Help", id: "help") {
            HelpView()
        }
        .windowResizability(.contentSize)
        .commandsRemoved()

        Settings {
            SettingsView()
        }
    }
}

/// Menu item that opens one of the auxiliary windows.
private struct OpenWindowButton: View {
    let title: LocalizedStringKey
    let windowID: String
    var shortcut: KeyEquivalent?

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let button = Button(title) { openWindow(id: windowID) }
        if let shortcut {
            button.keyboardShortcut(shortcut, modifiers: .command)
        } else {
            button
        }
    }
}
