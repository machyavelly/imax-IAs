import AppKit
import UniformTypeIdentifiers
import WebKit

/// The web view every tab uses. It makes the right-click menu's download
/// items actually save, adds "Send to AI" for the photo, video or file under
/// the pointer, and "Send Selected Text to" when text is selected.
final class IMaxWebView: WKWebView {

    var sendsMediaToAI = false
    var mediaEverywhere = false
    /// Where the menu was opened, in the page's own coordinates.
    private(set) var menuPoint = CGPoint.zero

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)

        let local = convert(event.locationInWindow, from: nil)
        let scale = max(magnification * pageZoom, 0.01)
        menuPoint = CGPoint(x: local.x / scale,
                            y: (isFlipped ? local.y : bounds.height - local.y) / scale)

        let ids = menu.items.map { $0.identifier?.rawValue ?? "" }

        // Text is selected: offer to send it, in every tab of the app.
        let hasSelection = ids.contains {
            $0 == "WKMenuItemIdentifierCopy" || $0.contains("LookUp") || $0.contains("SearchWeb")
        }
        if hasSelection {
            let send = NSMenuItem(title: L("Send Selected Text to"), action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for service in AIService.all {
                let item = NSMenuItem(title: service.name, action: #selector(sendSelectedText(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = service.id
                choices.addItem(item)
            }
            send.submenu = choices
            menu.insertItem(send, at: 0)
            menu.insertItem(.separator(), at: 1)
        }

        // Ad blocker: hide whatever was right-clicked on this site, for good.
        if AdBlocker.shared.enabled, let host = url?.host?.lowercased(),
           !AIService.all.contains(where: { host == $0.url.host?.lowercased() }) {
            let hide = NSMenuItem(title: L("Hide This Element"), action: #selector(hideElement(_:)), keyEquivalent: "")
            hide.target = self
            menu.addItem(.separator())
            menu.addItem(hide)
        }

        let onMedia = ids.contains { $0.contains("Image") || $0.contains("Media") || $0.contains("Video") }
        let onLink = ids.contains { $0.contains("Link") }
        guard onMedia || onLink || mediaEverywhere else { return }

        // WebKit's own "Download Image" / "Download Linked File" do nothing
        // outside Safari; point them at our download instead.
        var hasDownloadItem = false
        for item in menu.items where (item.identifier?.rawValue ?? "").contains("Download") {
            item.target = self
            item.action = #selector(saveToDownloads(_:))
            hasDownloadItem = true
        }
        if !hasDownloadItem {
            let save = NSMenuItem(title: mediaEverywhere ? L("Download to Mac") : L("Save to Downloads"),
                                  action: #selector(saveToDownloads(_:)), keyEquivalent: "")
            save.target = self
            if mediaEverywhere {
                menu.insertItem(save, at: 0)
            } else {
                menu.addItem(.separator())
                menu.addItem(save)
            }
        }

        guard sendsMediaToAI else { return }
        let preview = NSMenuItem(title: L("Quick Look"), action: #selector(quickLook(_:)), keyEquivalent: "")
        preview.target = self
        menu.insertItem(preview, at: 0)

        let send = NSMenuItem(title: L("Send to AI"), action: nil, keyEquivalent: "")
        let choices = NSMenu()
        for service in AIService.all {
            let item = NSMenuItem(title: service.name, action: #selector(sendToAI(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = service.id
            choices.addItem(item)
        }
        send.submenu = choices
        menu.insertItem(send, at: 0)
        menu.insertItem(.separator(), at: 2)
    }

    @objc private func hideElement(_ sender: NSMenuItem) {
        guard let host = url?.host?.lowercased() else { return }
        evaluateJavaScript(AdBlocker.hideScript) { result, _ in
            guard let selector = result as? String, !selector.isEmpty else { return }
            AdBlocker.shared.hide(selector, on: host)
        }
    }

    @objc private func sendSelectedText(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let service = AIService.service(id: id) else { return }
        PageSharing.sendSelection(in: self, to: service)
    }

    @objc private func quickLook(_ sender: NSMenuItem) {
        MediaGrabber.grab(from: self, toDownloads: false) { file in
            guard let file else {
                ServiceStore.shared.notify(L("Couldn't open that item. Download it first."))
                return
            }
            WebViewPool.shared.present(file, from: WebViewPool.shared.targetID(of: self))
        }
    }

    @objc private func saveToDownloads(_ sender: NSMenuItem) {
        MediaGrabber.grab(from: self, toDownloads: true) { file in
            guard let file else {
                ServiceStore.shared.notify(L("Couldn't save that item."))
                return
            }
            if let id = WebViewPool.shared.targetID(of: self) {
                WebViewPool.shared.recordDownload(file, for: id)
            }
            ServiceStore.shared.notify(L("Saved %@ to Downloads.", file.lastPathComponent))
        }
    }

    @objc private func sendToAI(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let service = AIService.service(id: id) else { return }
        ServiceStore.shared.notify(L("Getting the file…"), seconds: 30)
        MediaGrabber.grab(from: self, toDownloads: false) { file in
            guard let file else {
                ServiceStore.shared.notify(L("Couldn't get that item. Download it first, then use the bar at the bottom."))
                return
            }
            ServiceStore.shared.send(file: file, to: service)
        }
    }
}

/// Fetches whatever was right-clicked: a photo, a video, a document link.
enum MediaGrabber {

    /// Finds the photo, video or file link under a point — including one
    /// covered by a transparent layer, as WhatsApp's photos are.
    static let finder = """
    window.__imaxVideo = function (v) {
      var src = v.currentSrc || v.src || ((v.querySelector('source') || {}).src) || '';
      if (src && src.indexOf('blob:') !== 0) { return src; }
      var map = window.__imaxVideos || {};
      var host = location.hostname;
      // Instagram: the post's code, from its link or the address bar.
      if (host.indexOf('instagram.com') >= 0) {
        var box = v.closest('article') || v.closest('div[role="dialog"]') || document;
        var links = box.querySelectorAll('a[href*="/p/"], a[href*="/reel/"], a[href*="/reels/"]');
        var paths = [location.pathname];
        for (var i = 0; i < links.length; i++) { paths.unshift(links[i].getAttribute('href') || ''); }
        for (var j = 0; j < paths.length; j++) {
          var m = paths[j].match(/\\/(?:p|reel|reels)\\/([^\\/?#]+)/);
          if (m && map['ig:' + m[1]]) { return map['ig:' + m[1]]; }
        }
      }
      // X: the media id is in the video's poster image.
      if (host.indexOf('x.com') >= 0 || host.indexOf('twitter.com') >= 0) {
        var poster = v.getAttribute('poster') || '';
        var id = poster.match(/(\\d{6,})/);
        if (id && map['x:' + id[1]]) { return map['x:' + id[1]]; }
        var tweet = v.closest('article');
        var link = tweet && tweet.querySelector('a[href*="/status/"]');
        var sid = link && (link.getAttribute('href') || '').match(/status\\/(\\d+)/);
        if (sid && map['x:' + sid[1]]) { return map['x:' + sid[1]]; }
      }
      // Last resort: the newest .mp4 the page requested, without its byte range.
      var names = performance.getEntriesByType('resource').map(function (e) { return e.name; })
        .filter(function (n) { return /\\.mp4(\\?|$)/.test(n); });
      if (!names.length) { return map['ig:last'] || src; }
      try {
        var u = new URL(names[names.length - 1]);
        u.searchParams.delete('bytestart'); u.searchParams.delete('byteend');
        return u.toString();
      } catch (e) { return names[names.length - 1]; }
    };
    window.__imaxFind = function (x, y, start) {
      var candidates = [];
      if (start) { for (var el = start; el && el !== document; el = el.parentElement) { candidates.push(el); } }
      if (document.elementsFromPoint) {
        document.elementsFromPoint(x, y).forEach(function (el) { candidates.push(el); });
      }
      for (var i = 0; i < candidates.length; i++) {
        var el = candidates[i];
        if (el.tagName === 'IMG' && (el.currentSrc || el.src)) {
          return { kind: 'image', src: el.currentSrc || el.src, name: el.alt || '' };
        }
        if (el.tagName === 'VIDEO') {
          var source = window.__imaxVideo(el);
          if (source) { return { kind: 'video', src: source, name: '' }; }
        }
        var inner = el.querySelector && el.querySelector('img, video');
        if (inner && el.getBoundingClientRect) {
          var r = el.getBoundingClientRect();
          if (x >= r.left && x <= r.right && y >= r.top && y <= r.bottom && r.width < 2000) {
            var src = inner.tagName === 'VIDEO' ? window.__imaxVideo(inner) : (inner.currentSrc || inner.src);
            if (src) { return { kind: inner.tagName === 'VIDEO' ? 'video' : 'image', src: src, name: inner.alt || '' }; }
          }
        }
        if (el.tagName === 'A' && el.href) {
          return { kind: 'file', src: el.href, name: el.getAttribute('download') || '' };
        }
        var bg = el.style && el.style.backgroundImage;
        var m = bg && bg.match(/url\\(["']?([^"')]+)["']?\\)/);
        if (m) { return { kind: 'image', src: m[1], name: '' }; }
      }
      return null;
    };
    """

    /// Remembers what the pointer was on when the context menu opened. Listens
    /// on the window, first, so a page stopping the event can't hide it.
    static let contextRecorder = finder + """
    window.addEventListener('contextmenu', function (event) {
      window.__imaxContext = window.__imaxFind(event.clientX, event.clientY, event.target);
    }, true);
    """

    /// The page fetches blob: and data: items itself — they exist only inside it.
    private static let fetchScript = """
    const c = src ? { src: src, kind: kind, name: name } : window.__imaxContext;
    if (!c || !c.src) { return null; }
    const response = await fetch(c.src);
    const blob = await response.blob();
    const bytes = new Uint8Array(await blob.arrayBuffer());
    let binary = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    }
    return { b64: btoa(binary), type: blob.type || '', kind: c.kind, name: c.name || '' };
    """

    static func grab(from webView: IMaxWebView, toDownloads: Bool, completion: @escaping (URL?) -> Void) {
        let folder = toDownloads ? nil : PageSharing.folder
        let point = webView.menuPoint
        let resolve = """
        (function () {
          var c = window.__imaxContext;
          if (!c && window.__imaxFind) { c = window.__imaxFind(\(point.x), \(point.y), null); window.__imaxContext = c; }
          return c ? JSON.stringify(c) : null;
        })();
        """
        webView.evaluateJavaScript(resolve) { result, error in
            guard let json = result as? String,
                  let data = json.data(using: .utf8),
                  let context = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let source = context["src"] as? String,
                  let url = URL(string: source) else {
                AppLog.send("grab: nothing found under the pointer at \(point) (\(error?.localizedDescription ?? "no error"))")
                completion(nil)
                return
            }
            AppLog.send("grab: \(context["kind"] ?? "?") \(source.prefix(120))")

            // Ordinary web addresses download with the tab's own sign-in.
            if url.scheme == "http" || url.scheme == "https" {
                WebViewPool.shared.download(url, in: webView, to: folder) { file in
                    AppLog.send("grab: web download \(file?.path ?? "failed")")
                    DispatchQueue.main.async { completion(file) }
                }
                return
            }

            // blob: and data: — WhatsApp photos and videos are these.
            fetchInPage(webView, src: "", kind: "", name: "", folder: folder, completion: completion)
        }
    }

    /// Fetches a blob: or data: address inside the page that owns it and saves
    /// it with the right extension. Used for right-clicked photos and for files
    /// a page opens in a new window (WhatsApp documents).
    static func fetchInPage(_ webView: WKWebView, src: String, kind: String, name: String,
                            folder: URL?, completion: @escaping (URL?) -> Void) {
        let arguments: [String: Any] = ["src": src, "kind": kind, "name": name]
        webView.callAsyncJavaScript(fetchScript, arguments: arguments, in: nil, in: .page) { result in
                switch result {
                case .failure(let error):
                    AppLog.send("grab: page fetch failed — \(error.localizedDescription)")
                    completion(nil)
                case .success(let value):
                    guard let info = value as? [String: Any],
                          let b64 = info["b64"] as? String,
                          let bytes = Data(base64Encoded: b64) else {
                        AppLog.send("grab: page returned no data")
                        completion(nil)
                        return
                    }
                    let file = destination(in: folder, info: info, bytes: bytes)
                    do {
                        try bytes.write(to: file)
                        AppLog.send("grab: saved \(bytes.count) bytes to \(file.path)")
                        completion(file)
                    } catch {
                        AppLog.send("grab: couldn't write \(file.path) — \(error.localizedDescription)")
                        completion(nil)
                    }
                }
        }
    }

    /// A readable, unused file name with the right extension:
    /// "WhatsApp Image 2026-12-05 at 19-25-53.jpg".
    private static func destination(in folder: URL?, info: [String: Any], bytes: Data) -> URL {
        let dir = folder ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let type = info["type"] as? String ?? ""
        let kind = info["kind"] as? String ?? "file"
        let ext = FileTypes.ext(forMime: type) ?? FileTypes.sniff(bytes) ?? "bin"

        var base = (info["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty || base.count > 80 {
            let stamp = DateFormatter()
            stamp.dateFormat = "yyyy-MM-dd 'at' HH-mm-ss"
            base = (kind == "image" ? L("Image") : kind == "video" ? L("Video") : L("File")) + " " + stamp.string(from: Date())
        }
        base = base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if !FileTypes.hasKnownExtension(base) { base += "." + ext }

        let stem = (base as NSString).deletingPathExtension
        let suffix = (base as NSString).pathExtension
        var file = dir.appendingPathComponent(base)
        var index = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = dir.appendingPathComponent("\(stem) \(index).\(suffix)")
            index += 1
        }
        return file
    }
}
