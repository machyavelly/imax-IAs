import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

/// Hands a real file to a chat page and makes sure it arrived.
///
/// Why sends used to vanish: a chat page shows its message box before the
/// site's code is running (the page is "hydrating"). A file handed over in that
/// moment is silently ignored. So every send now:
///   1. waits until the page has loaded AND its code is attached to the box;
///   2. tries the page's own upload field, then a real ⌘V paste of the file
///      (the same as copying it in the Finder and pasting), then a drop;
///   3. after each try, checks the page for the attachment before moving on.
/// Every step is written to ~/Library/Logs/iMax IA/send.log.
enum FileUploader {

    /// Large enough for documents, images and short videos.
    static let sizeLimit = 100 * 1024 * 1024

    enum Outcome {
        case attached
        case probablyAttached   // handed over, but the page showed no sign of it
        case tooLarge
        case unreadable
        case noComposer
    }

    // MARK: - Files

    static func upload(_ file: URL, into webView: WKWebView,
                       completion: @escaping (Outcome) -> Void) {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= sizeLimit else {
            AppLog.send("upload: \(file.lastPathComponent) is \(size) bytes — over the limit")
            completion(.tooLarge); return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = try? Data(contentsOf: file) else {
                AppLog.send("upload: couldn't read \(file.path)")
                DispatchQueue.main.async { completion(.unreadable) }
                return
            }
            let payload: [String: Any] = [
                "b64": data.base64EncodedString(),
                "name": file.lastPathComponent,
                "mime": UTType(filenameExtension: file.pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream",
                "mode": "input"
            ]
            DispatchQueue.main.async {
                whenReady(webView) { ready in
                    guard ready else {
                        AppLog.send("upload: no message box after waiting — giving up")
                        completion(.noComposer); return
                    }
                    attempt(["input", "paste", "drop"], file: file, payload: payload,
                            webView: webView, completion: completion)
                }
            }
        }
    }

    /// Tries each way in turn until the page shows the attachment.
    private static func attempt(_ ways: [String], file: URL, payload: [String: Any],
                                webView: WKWebView, completion: @escaping (Outcome) -> Void) {
        guard let way = ways.first else {
            AppLog.send("upload: no sign of the file on the page after every method")
            completion(.probablyAttached); return
        }
        let rest = Array(ways.dropFirst())
        snapshot(payload, webView: webView) { before in
            let next = {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    snapshot(payload, webView: webView) { after in
                        if arrived(before: before, after: after) {
                            AppLog.send("upload: attached by \(way) (\(before) → \(after))")
                            completion(.attached)
                        } else {
                            AppLog.send("upload: \(way) left no sign (\(before) → \(after))")
                            attempt(rest, file: file, payload: payload, webView: webView,
                                    completion: completion)
                        }
                    }
                }
            }
            switch way {
            case "paste":
                nativePaste(file, into: webView, then: next)
            default:
                var p = payload
                p["mode"] = way
                run(attachScript, p, in: webView) { answer in
                    AppLog.send("upload: \(way) → \(answer)")
                    if answer == "skip" {
                        attempt(rest, file: file, payload: payload, webView: webView,
                                completion: completion)
                    } else {
                        next()
                    }
                }
            }
        }
    }

    /// The real thing: puts the file on the pasteboard, clicks into the message
    /// box and sends ⌘V to the page — a trusted paste the site can't tell from
    /// one you make yourself. The pasteboard is put back afterwards.
    private static func nativePaste(_ file: URL, into webView: WKWebView, then: @escaping () -> Void) {
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        board.clearContents()
        board.writeObjects([file as NSURL])

        NSApp.activate(ignoringOtherApps: true)
        webView.window?.makeKeyAndOrderFront(nil)
        webView.window?.makeFirstResponder(webView)
        run(focusScript, [:], in: webView) { answer in
            AppLog.send("upload: paste focus → \(answer)")
            let pasted = NSApp.sendAction(#selector(NSText.paste(_:)), to: webView, from: nil)
            AppLog.send("upload: paste sent → \(pasted)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                board.clearContents()
                if !saved.isEmpty { board.writeObjects(saved) }
            }
            then()
        }
    }

    // MARK: - Proof

    /// A count of the things an attachment adds to a chat page.
    private static func snapshot(_ payload: [String: Any], webView: WKWebView,
                                 completion: @escaping (String) -> Void) {
        run(snapshotScript, ["name": payload["name"] ?? ""], in: webView) { completion($0) }
    }

    private static func arrived(before: String, after: String) -> Bool {
        let a = before.split(separator: ",").compactMap { Int($0) }
        let b = after.split(separator: ",").compactMap { Int($0) }
        guard a.count == 4, b.count == 4 else { return false }
        return zip(a, b).contains { $0.1 > $0.0 }
    }

    // MARK: - Text

    /// Types text into the message box without sending it.
    static func insertText(_ text: String, into webView: WKWebView,
                           completion: @escaping (Bool) -> Void) {
        whenReady(webView) { ready in
            guard ready else { completion(false); return }
            run(textScript, ["text": text], in: webView) { completion($0 == "ok") }
        }
    }

    // MARK: - Readiness

    /// Waits until the page has loaded (up to 45 s), then until the site's own
    /// code is attached to the message box (up to 15 s more), then a moment.
    static func whenReady(_ webView: WKWebView, then action: @escaping (Bool) -> Void) {
        func hydrated(_ waited: TimeInterval) {
            run(readyScript, [:], in: webView) { answer in
                if answer == "yes" {
                    AppLog.send("upload: page ready after \(Int(waited)) s")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { action(true) }
                } else if waited >= 60 {
                    AppLog.send("upload: page not ready after 60 s (\(answer))")
                    action(answer == "box")
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { hydrated(waited + 0.5) }
                }
            }
        }
        func loaded(_ waited: TimeInterval) {
            if webView.isLoading && waited < 45 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { loaded(waited + 0.3) }
            } else {
                hydrated(waited)
            }
        }
        // A web view that was just created hasn't started loading yet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { loaded(0.8) }
    }

    private static func run(_ script: String, _ arguments: [String: Any], in webView: WKWebView,
                            completion: @escaping (String) -> Void) {
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { result in
            switch result {
            case .success(let value):
                completion((value as? String) ?? "none")
            case .failure(let error):
                AppLog.send("upload: script error — \(error.localizedDescription)")
                completion("error")
            }
        }
    }

    // MARK: - Scripts

    private static let composerSelector =
        "#prompt-textarea, div.ProseMirror[contenteditable=\"true\"], rich-textarea [contenteditable=\"true\"], [contenteditable=\"true\"][role=\"textbox\"], [contenteditable=\"true\"], textarea, [role=\"textbox\"]"

    /// "yes" once the page's own code (React, Angular, ProseMirror) owns the box.
    private static let readyScript = """
    const box = document.querySelector('\(composerSelector)');
    if (!box || document.readyState !== 'complete') { return 'no'; }
    const owned = (el) => el && Object.keys(el).some(k =>
      k.startsWith('__react') || k === '__ngContext__' || k === 'pmViewDesc' || k.startsWith('__vue'));
    let el = box;
    for (let i = 0; i < 6 && el; i++, el = el.parentElement) { if (owned(el)) { return 'yes'; } }
    if (box.classList.contains('ProseMirror') && box.pmViewDesc) { return 'yes'; }
    if (document.querySelector('[ng-version]')) { return 'yes'; }
    return 'box';
    """

    /// Clicks into the message box so a paste lands there.
    private static let focusScript = """
    const box = document.querySelector('\(composerSelector)');
    if (!box) { return 'none'; }
    box.focus();
    if (box.isContentEditable) {
      const range = document.createRange();
      range.selectNodeContents(box);
      range.collapse(false);
      const sel = window.getSelection();
      sel.removeAllRanges();
      sel.addRange(range);
    }
    return 'focused';
    """

    /// Counts: file name shown, blob/data previews, remove buttons, file chips.
    private static let snapshotScript = """
    const stem = name.replace(/\\.[^.]+$/, '').toLowerCase().slice(0, 12);
    const text = (document.body.innerText || '').toLowerCase();
    const labels = Array.from(document.querySelectorAll('[title], [aria-label], img[alt]'))
      .map(e => ((e.getAttribute('title') || '') + ' ' + (e.getAttribute('aria-label') || '') + ' ' +
                 (e.getAttribute('alt') || '')).toLowerCase());
    const named = stem && (text.includes(stem) || labels.some(l => l.includes(stem))) ? 1 : 0;
    const previews = document.querySelectorAll('img[src^="blob:"], img[src^="data:image"], video[src^="blob:"]').length;
    const removers = labels.filter(l => /remove|remover|delete|excluir|entfernen|supprimer|eliminar|rimuovi|discard/.test(l)).length;
    const chips = document.querySelectorAll('[data-testid*="attachment" i], [data-testid*="file" i], [class*="attachment" i], uploader-file-preview, [data-test-id*="file" i]').length;
    return [named, previews, removers, chips].join(',');
    """

    /// mode "input": the page's own upload field; "drop": dropped onto the box.
    private static let attachScript = """
    const binary = atob(b64);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i); }
    const file = new File([bytes], name, { type: mime, lastModified: Date.now() });
    const transfer = new DataTransfer();
    transfer.items.add(file);
    const box = document.querySelector('\(composerSelector)');

    if (mode === 'input') {
      const ext = '.' + name.split('.').pop().toLowerCase();
      const accepts = (input) => {
        const rule = (input.getAttribute('accept') || '').toLowerCase();
        if (!rule) { return true; }
        return rule.split(',').map(s => s.trim()).some(r =>
          r === mime || r === ext || (r.endsWith('/*') && mime.startsWith(r.slice(0, -1))));
      };
      const inputs = Array.from(document.querySelectorAll('input[type=file]')).filter(i => !i.disabled);
      const input = inputs.find(i => accepts(i) && !i.hasAttribute('webkitdirectory'));
      if (!input) { return 'skip'; }
      input.files = transfer.files;
      input.dispatchEvent(new Event('input', { bubbles: true }));
      input.dispatchEvent(new Event('change', { bubbles: true }));
      return 'input (' + inputs.length + ' fields)';
    }

    if (!box) { return 'skip'; }
    const target = box.closest('form') || box.parentElement || box;
    for (const type of ['dragenter', 'dragover', 'drop']) {
      const event = new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: transfer });
      if (!event.dataTransfer) { Object.defineProperty(event, 'dataTransfer', { value: transfer }); }
      target.dispatchEvent(event);
    }
    return 'drop';
    """

    /// Inserts text at the cursor in the message box, without sending it.
    private static let textScript = """
    const box = document.querySelector('\(composerSelector)');
    if (!box) { return 'none'; }
    box.focus();
    if (box.isContentEditable) {
      document.execCommand('insertText', false, text);
    } else {
      const setter = Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, 'value').set;
      setter.call(box, (box.value ? box.value + '\\n' : '') + text);
      box.dispatchEvent(new Event('input', { bubbles: true }));
    }
    return 'ok';
    """
}
