import AppKit
import SwiftUI
import WebKit

/// Sends what a web tab is showing — its link, its text, or a file it
/// downloaded — to one of the assistants.
enum PageSharing {

    /// Where page text is written before it is attached. Cleared at each launch.
    static let folder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iMax IA/Shared", isDirectory: true)
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static func page(_ targetID: String) -> (url: URL, title: String, webView: WKWebView)? {
        let pool = WebViewPool.shared
        guard let webView = pool.existingWebView(for: targetID),
              let url = pool.urls[targetID] ?? webView.url else { return nil }
        let title = pool.titles[targetID] ?? webView.title ?? ""
        return (url, title.isEmpty ? (url.host ?? url.absoluteString) : title, webView)
    }

    /// The page's title and address, typed into the message box.
    static func sendLink(from targetID: String, to service: AIService) {
        guard let page = page(targetID) else {
            ServiceStore.shared.notify(L("Open a page first."))
            return
        }
        ServiceStore.shared.send(text: "\(page.title)\n\(page.url.absoluteString)", to: service)
    }

    /// The text selected in the page — in the page itself, a text field or a
    /// frame of the same site. Empty when nothing is selected.
    private static let selectionScript = """
    (function () {
      function pick(doc) {
        var a = doc.activeElement;
        if (a && (a.tagName === 'TEXTAREA' || a.tagName === 'INPUT') &&
            typeof a.selectionStart === 'number' && a.selectionEnd > a.selectionStart) {
          return a.value.substring(a.selectionStart, a.selectionEnd);
        }
        var s = doc.getSelection ? doc.getSelection() : null;
        var text = s ? s.toString() : '';
        if (text.trim()) { return text; }
        var frames = doc.querySelectorAll('iframe, frame');
        for (var i = 0; i < frames.length; i++) {
          try {
            var inner = frames[i].contentDocument;
            if (inner) { var t = pick(inner); if (t.trim()) { return t; } }
          } catch (e) {}
        }
        return '';
      }
      return pick(document);
    })()
    """

    /// The page on screen now, in any section: an assistant, a pinned chat,
    /// a cloud, a social site or the current browser tab.
    static var currentTargetID: String? {
        let store = ServiceStore.shared
        if case .browser = store.selection { return BrowserTabs.shared.current?.targetID }
        return store.activeFillTargetID
    }

    /// Only the selected text, typed into the message box of a new chat, unsent.
    static func sendSelection(from targetID: String?, to service: AIService) {
        guard let targetID, let webView = WebViewPool.shared.existingWebView(for: targetID) else {
            ServiceStore.shared.notify(L("Open a page first."))
            return
        }
        sendSelection(in: webView, to: service)
    }

    static func sendSelection(in webView: WKWebView, to service: AIService) {
        webView.evaluateJavaScript(selectionScript) { result, _ in
            let selected = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if selected.isEmpty {
                ServiceStore.shared.notify(L("Select some text first."))
            } else {
                ServiceStore.shared.send(text: selected, to: service)
            }
        }
    }

    /// The selected text, typed into the message box of a new chat, unsent.
    /// With nothing selected, the readable text of the whole page, attached as
    /// a .txt file — useful when the assistant can't open the address itself:
    /// a signed-in page, a private document, a chat.
    static func sendText(from targetID: String, to service: AIService) {
        guard let page = page(targetID) else {
            ServiceStore.shared.notify(L("Open a page first."))
            return
        }
        page.webView.evaluateJavaScript(selectionScript) { result, _ in
            let selected = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if selected.isEmpty {
                sendWholePage(page, to: service)
            } else {
                ServiceStore.shared.send(text: selected, to: service)
            }
        }
    }

    private static func sendWholePage(_ page: (url: URL, title: String, webView: WKWebView),
                                      to service: AIService) {
        ServiceStore.shared.notify(L("Reading the page…"))
        let script = "document.body ? document.body.innerText : ''"
        page.webView.evaluateJavaScript(script) { result, _ in
            let body = (result as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else {
                ServiceStore.shared.notify(L("This page has no readable text."))
                return
            }
            let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
            let content = "\(page.title)\n\(page.url.absoluteString)\nSaved \(stamp)\n\n"
                + String(body.prefix(400_000))
            let file = folder.appendingPathComponent(fileName(for: page.title))
            do {
                try content.write(to: file, atomically: true, encoding: .utf8)
                ServiceStore.shared.send(file: file, to: service)
            } catch {
                ServiceStore.shared.notify(L("Couldn't save the page text: %@", error.localizedDescription))
            }
        }
    }

    private static func fileName(for title: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_."))
        let cleaned = String(title.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
            .split(separator: " ").joined(separator: " ")
        let name = cleaned.isEmpty ? "Page" : String(cleaned.prefix(80))
        return name + ".txt"
    }
}

/// The paper-plane menu. Safari and Cloud tabs can send the page itself;
/// Social tabs send files only — what people sent you, once downloaded.
struct SendToAIMenu: View {
    let targetID: String
    var sharesPage = true
    @ObservedObject private var pool = WebViewPool.shared

    var body: some View {
        Menu {
            Menu("Send Selected Text") {
                ForEach(AIService.all) { service in
                    Button(service.name) { PageSharing.sendSelection(from: targetID, to: service) }
                }
            }
            if sharesPage {
                Menu("Send Link") {
                    ForEach(AIService.all) { service in
                        Button(service.name) { PageSharing.sendLink(from: targetID, to: service) }
                    }
                }
                Menu("Send Page Text") {
                    ForEach(AIService.all) { service in
                        Button(service.name) { PageSharing.sendText(from: targetID, to: service) }
                    }
                }
            }

            // Clouds: choose an assistant, then download a file from the drive —
            // it goes straight to that assistant, in a new chat.
            if WebApp.cloud.contains(where: { $0.id == targetID }) {
                Menu("Send Next Download To") {
                    ForEach(AIService.all) { service in
                        Button {
                            pool.sendNextDownload[targetID] = service.id
                            ServiceStore.shared.notify(L("Now download a file — it goes to %@.", service.name), seconds: 6)
                        } label: {
                            if pool.sendNextDownload[targetID] == service.id {
                                Label(service.name, systemImage: "checkmark")
                            } else {
                                Text(service.name)
                            }
                        }
                    }
                    if pool.sendNextDownload[targetID] != nil {
                        Divider()
                        Button("Cancel") { pool.sendNextDownload[targetID] = nil }
                    }
                }
                Divider()
            }

            let files = pool.recentDownloads[targetID] ?? []
            if files.isEmpty {
                if !sharesPage {
                    Divider()
                    Text("Right-click a photo, video or file to send it,")
                    Text("or download one — it will show up here.")
                }
            } else {
                Divider()
                ForEach(files, id: \.self) { file in
                    Menu(L("Send “%@”", file.lastPathComponent)) {
                        ForEach(AIService.all) { service in
                            Button(service.name) { ServiceStore.shared.send(file: file, to: service) }
                        }
                    }
                }
            }
        } label: {
            Label("Send to AI", systemImage: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .help(sharesPage ? L("Send this page or a file you downloaded here to an assistant")
                         : L("Send a photo, video or file from this chat to an assistant"))
    }
}
