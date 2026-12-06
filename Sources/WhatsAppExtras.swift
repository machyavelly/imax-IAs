import AppKit
import WebKit

/// Additions to WhatsApp Web, like the Watusi tweak on the iPhone:
/// the button column on the right, deleted and edited messages kept, ghost
/// mode (no blue ticks, online, typing or recording) and statuses viewed
/// secretly and saved.
enum WhatsAppExtras {

    static var keepsDeleted: Bool { flag("whatsappKeepDeleted") }

    /// Ghost mode switches, all in Settings › General › WhatsApp.
    enum Ghost: String, CaseIterable, Identifiable {
        case readReceipts = "wa.hideReadReceipts"
        case online = "wa.hideOnline"
        case typing = "wa.hideTyping"
        case status = "wa.hideStatusViews"
        case saveStatus = "wa.saveStatuses"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .readReceipts: return L("Hide blue ticks (read receipts)")
            case .online: return L("Hide online and freeze last seen")
            case .typing: return L("Hide typing and recording")
            case .status: return L("View statuses without appearing as a viewer")
            case .saveStatus: return L("Save every status photo and video")
            }
        }

        var isOn: Bool { WhatsAppExtras.flag(rawValue, default: self == .saveStatus) }
    }

    static func flag(_ key: String, default value: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? (key == "whatsappKeepDeleted" ? true : value)
    }

    static func setGhost(_ option: Ghost, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: option.rawValue)
        // Takes effect at once in the open WhatsApp tab.
        WebViewPool.shared.existingWebView(for: "whatsapp")?
            .evaluateJavaScript("window.__imaxGhost = \(ghostJSON());", completionHandler: nil)
    }

    static func ghostJSON() -> String {
        let values: [String: Bool] = [
            "readReceipts": Ghost.readReceipts.isOn, "online": Ghost.online.isOn,
            "typing": Ghost.typing.isOn, "status": Ghost.status.isOn,
            "saveStatus": Ghost.saveStatus.isOn, "keep": keepsDeleted
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: values),
              let json = String(data: data, encoding: .utf8) else { return "{}" }
        return json
    }

    static func install(into controller: WKUserContentController) {
        controller.add(PageLog.shared, name: "imaxLog")
        controller.add(WhatsAppArchive.shared, name: "imaxArchive")
        controller.addUserScript(WKUserScript(source: "window.__imaxGhost = \(ghostJSON());",
                                              injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: railScript, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true))
        let source = archiveScript
            .replacingOccurrences(of: "__IMAX_SAVED__", with: WhatsAppArchive.shared.snapshotJSON())
            .replacingOccurrences(of: "__IMAX_DELETED_LABEL__", with: jsString(L("Deleted — kept by iMax IA")))
            .replacingOccurrences(of: "__IMAX_EDITED_LABEL__", with: jsString(L("Before it was edited:")))
            .replacingOccurrences(of: "__IMAX_ARCHIVE_LABEL__", with: jsString(L("Saved in the WhatsApp Archive:")))
            .replacingOccurrences(of: "__IMAX_PHOTO__", with: jsString(L("photo")))
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: true))
    }

    /// A Swift string as a JavaScript string literal.
    private static func jsString(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let json = String(data: data, encoding: .utf8) else { return "''" }
        return String(json.dropFirst().dropLast())
    }

    /// Moves the button column (Chats, Calls, Status, Channels, Communities,
    /// Meta AI, Media, Profile) to the right edge, keeps the panels it opens in
    /// their place, and makes the scroll bars thin.
    private static let railScript = """
    (function () {
      var log = function (text) {
        try { window.webkit.messageHandlers.imaxLog.postMessage(String(text)); } catch (e) {}
      };
      var reported = {};
      function once(key, text) { if (!reported[key]) { reported[key] = true; log(text); } }

      var css = document.createElement('style');
      css.textContent =
        '#app ::-webkit-scrollbar{width:6px!important;height:6px!important;background:transparent!important}' +
        '#app ::-webkit-scrollbar-track{background:transparent!important;border:none!important}' +
        '#app ::-webkit-scrollbar-thumb{background:rgba(134,150,160,.35)!important;border-radius:3px!important;border:none!important}' +
        '#app ::-webkit-scrollbar-corner{background:transparent!important}' +
        '[data-imax-rail]{order:99!important;border-right:none!important;border-inline-end:none!important;' +
        'border-left:1px solid rgba(134,150,160,.18)!important}' +
        '[data-imax-shift]{left:0!important;border-left:none!important}' +
        '[data-imax-layer]>:last-child{margin-right:var(--imax-rail,64px)!important}' +
        '[data-imax-nomargin]{margin-left:0!important;border-left:none!important}' +
        '#app [data-imax-list] ::-webkit-scrollbar,#app [data-imax-list]::-webkit-scrollbar{width:0!important;height:0!important;display:none!important}' +
        '#app [data-imax-list] *{scrollbar-width:none!important}';
      (document.head || document.documentElement).appendChild(css);

      function findRail() {
        var tall = window.innerHeight * 0.6;
        var all = document.querySelectorAll('header, nav, div');
        for (var i = 0; i < all.length; i++) {
          var n = all[i];
          var r = n.getBoundingClientRect();
          if (r.width < 40 || r.width > 110 || r.height < tall || r.left > 8) { continue; }
          if (n.querySelectorAll('button, [role="button"], a').length < 3) { continue; }
          var parent = n.parentElement;
          if (!parent || parent.getBoundingClientRect().width < r.width * 4) { continue; }
          return n;
        }
        return null;
      }

      // WhatsApp keeps room for the rail at the left: panels one rail-width from
      // the left, and full-width layers (where Calls, Status, Channels... open)
      // whose first column has a rail-width margin. That margin left a gray
      // line through the chat list, and the layers covered the rail.
      function fixPanels(rail) {
        var row = rail.parentElement;
        var width = rail.getBoundingClientRect().width;
        var box = row.getBoundingClientRect();
        row.style.setProperty('--imax-rail', width + 'px');
        // The chat list: its scroll bar is hidden, scrolling still works.
        for (var k = 0; k < row.children.length; k++) {
          var col = row.children[k];
          if (col === rail || col.hasAttribute('data-imax-list')) { continue; }
          var cr = col.getBoundingClientRect(), cp = getComputedStyle(col).position;
          if ((cp === 'relative' || cp === 'static') && Math.abs(cr.left - box.left) <= 4 &&
              cr.width >= 200 && cr.width < box.width * 0.6 && cr.height >= box.height * 0.5) {
            col.setAttribute('data-imax-list', '1');
            once('list', 'rail: hid the scroll bar of the chat list');
          }
        }
        var nodes = row.querySelectorAll(':scope > *, :scope > * > *, :scope > * > * > *');
        for (var i = 0; i < nodes.length; i++) {
          var el = nodes[i];
          if (el === rail || rail.contains(el)) { continue; }
          var r = el.getBoundingClientRect();
          if (r.width < 150 || r.height < box.height * 0.5) { continue; }
          var cs = getComputedStyle(el);
          var offset = r.left - box.left;
          if (cs.position === 'absolute' || cs.position === 'fixed') {
            if (el.hasAttribute('data-imax-shift') || el.hasAttribute('data-imax-layer')) { continue; }
            if (Math.abs(offset - width) <= 4 && r.width <= box.width - width + 4) {
              el.setAttribute('data-imax-shift', '1');
              once('shift', 'rail: moved a panel to the left edge');
            } else if (Math.abs(offset) <= 4 && Math.abs(r.width - box.width) <= 4) {
              el.setAttribute('data-imax-layer', '1');
              once('layer', 'rail: kept a full-width layer clear of the rail');
            }
          } else if (!el.hasAttribute('data-imax-nomargin') &&
                     Math.abs(parseFloat(cs.marginLeft) - width) <= 4) {
            el.setAttribute('data-imax-nomargin', '1');
            once('margin', 'rail: removed the rail-width margin of a panel');
          }
        }
      }

      function apply() {
        if (window.innerWidth < 500) { return; }
        var rail = document.querySelector('[data-imax-rail]');
        if (!rail || !document.contains(rail)) {
          rail = findRail();
          if (!rail) { return; }
          rail.setAttribute('data-imax-rail', '1');
          once('found', 'rail: found ' + rail.tagName.toLowerCase());
        }
        fixPanels(rail);
      }

      var pending = false;
      function schedule() {
        if (pending) { return; }
        pending = true;
        requestAnimationFrame(function () { pending = false; try { apply(); } catch (e) { once('err', 'rail: ' + e); } });
      }
      new MutationObserver(schedule).observe(document.documentElement, { childList: true, subtree: true });
      window.addEventListener('resize', schedule);
      setInterval(schedule, 1500);
    })();
    """

    /// Keeps messages, edits and media; restores deleted ones on screen; ghost
    /// mode and statuses. Works with WhatsApp's own message list, so it sees
    /// every message that arrives in any chat, not only those on screen.
    private static let archiveScript = """
    (function () {
      var saved = __IMAX_SAVED__;
      var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.imaxArchive;
      function post(body) { if (handler) { try { handler.postMessage(body); } catch (e) {} } }
      function say(text) { try { window.webkit.messageHandlers.imaxLog.postMessage(String(text)); } catch (e) {} }
      function ghost(key) { return !!(window.__imaxGhost && window.__imaxGhost[key]); }
      var deletedText = /^(this message was deleted|you deleted this message|esta mensagem foi apagada|você apagou esta mensagem|mensagem apagada|se eliminó este mensaje|eliminaste este mensaje|diese nachricht wurde gelöscht|du hast diese nachricht gelöscht|ce message a été supprimé|vous avez supprimé ce message|questo messaggio è stato eliminato|hai eliminato questo messaggio)\\.?$/i;

      // ---- WhatsApp's modules ----
      function moduleNames() {
        try {
          var dbg = window.require && window.require('__debug');
          if (dbg && dbg.modulesMap) { return Object.keys(dbg.modulesMap); }
        } catch (e) {}
        return [];
      }
      function moduleExports(name) {
        try {
          var entry = window.require('__debug').modulesMap[name];
          if (entry && entry.exports) { return entry.exports; }
        } catch (e) {}
        return null;
      }
      function collections() {
        try {
          if (window.require) {
            var c = window.require('WAWebCollections');
            if (c && c.Msg) { return c; }
          }
        } catch (e) {}
        return null;
      }

      // ---- Ghost mode: wrap the functions that announce you ----
      var blockers = {
        sendSeen: 'readReceipts', markSeen: 'readReceipts',
        sendPresenceAvailable: 'online',
        markComposing: 'typing', markRecording: 'typing',
        sendReadStatus: 'status', markStatusRead: 'status', sendStatusSeen: 'status',
        markStatusSeen: 'status', sendStatusReadReceipt: 'status'
      };
      var patched = {};
      var unavailable = null;
      function patchModules() {
        var names = moduleNames();
        for (var i = 0; i < names.length; i++) {
          var name = names[i];
          if (name.indexOf('WAWeb') !== 0) { continue; }
          var exp = moduleExports(name);
          if (!exp || typeof exp !== 'object') { continue; }
          if (typeof exp.sendPresenceUnavailable === 'function') { unavailable = exp.sendPresenceUnavailable; }
          for (var fn in blockers) {
            if (typeof exp[fn] !== 'function' || exp[fn].__imax) { continue; }
            (function (target, fnName, option, moduleName) {
              var original = target[fnName];
              var wrapper = function () {
                if (ghost(option)) { return Promise.resolve(); }
                // Opening a status can also go through sendSeen on the status chat.
                if (fnName === 'sendSeen' && ghost('status')) {
                  try {
                    var a = arguments[0];
                    var chat = a && a.chat ? a.chat : a;
                    var cid = chat && chat.id ? String(chat.id._serialized || chat.id) : '';
                    if (cid.indexOf('status@broadcast') === 0) { return Promise.resolve(); }
                  } catch (e) {}
                }
                return original.apply(this, arguments);
              };
              wrapper.__imax = true;
              try {
                target[fnName] = wrapper;
                if (target[fnName] === wrapper) {
                  patched[moduleName + '.' + fnName] = true;
                  say('ghost: ready — ' + moduleName + '.' + fnName);
                }
              } catch (e) {}
            })(exp, fn, blockers[fn], name);
          }
        }
      }
      setInterval(function () {
        try { patchModules(); } catch (e) {}
        if (ghost('online') && unavailable) { try { unavailable(); } catch (e) {} }
      }, 4000);

      // ---- Finding a message's id from what is on screen ----
      function idOf(el) {
        for (var n = el; n && n !== document.body; n = n.parentElement) {
          var d = n.getAttribute && n.getAttribute('data-id');
          if (d && /^(true|false)_/.test(d)) { return d; }
        }
        for (var m = el, depth = 0; m && depth < 10; m = m.parentElement, depth++) {
          var key = Object.keys(m).find(function (k) { return k.indexOf('__reactFiber') === 0; });
          if (!key) { continue; }
          for (var f = m[key], i = 0; f && i < 60; f = f.return, i++) {
            var p = f.memoizedProps;
            if (!p) { continue; }
            var msg = p.msg || p.message || (p.data && (p.data.msg || p.data.message));
            if (msg && msg.id && msg.id._serialized) { return msg.id._serialized; }
            if (p.msgId && p.msgId._serialized) { return p.msgId._serialized; }
          }
          break;
        }
        return null;
      }

      // ---- Keeping messages ----
      var mediaTypes = ['image', 'video', 'document', 'ptt', 'audio', 'sticker'];
      function titleOf(store, msg) {
        try {
          var chat = msg.chat || (store.Chat && store.Chat.get(msg.id.remote));
          return (chat && (chat.formattedTitle || chat.name || (chat.contact && (chat.contact.name || chat.contact.pushname)))) || '';
        } catch (e) { return ''; }
      }
      function isStatus(msg) {
        try { return String(msg.id.remote._serialized || msg.id.remote).indexOf('status@broadcast') === 0; } catch (e) { return false; }
      }
      function download(msg, id, chat) {
        if ((msg.size || 0) > 100 * 1024 * 1024) { return; }
        var manager = null;
        try { manager = window.require('WAWebDownloadManager').downloadManager; } catch (e) {}
        if (!manager) { return; }
        saved[id] = saved[id] || {};
        saved[id].f = 'pending';
        manager.downloadAndMaybeDecrypt({
          directPath: msg.directPath, encFilehash: msg.encFilehash, filehash: msg.filehash,
          mediaKey: msg.mediaKey, mediaKeyTimestamp: msg.mediaKeyTimestamp, type: msg.type,
          signal: (new AbortController()).signal
        }).then(function (buffer) {
          var blob = new Blob([buffer], { type: msg.mimetype || '' });
          var reader = new FileReader();
          reader.onload = function () {
            post({ kind: 'media', id: id, chat: chat, type: msg.mimetype || '', name: msg.filename || '',
                   folder: isStatus(msg) ? 'Status' : 'Media', data: reader.result });
          };
          reader.readAsDataURL(blob);
        }).catch(function () { if (saved[id]) { saved[id].f = null; } });
      }
      function record(store, msg, fetchMedia) {
        var id = msg && msg.id && msg.id._serialized;
        if (!id || msg.type === 'revoked' || msg.type === 'ciphertext') { return; }
        var status = isStatus(msg);
        if (!ghost('keep') && !status) { return; }
        if (status && !ghost('saveStatus')) { return; }
        var chat = status ? ('Status — ' + (msg.notifyName || titleOf(store, msg))) : titleOf(store, msg);
        var text = msg.type === 'chat' ? (msg.body || '') : (msg.caption || '');
        if (text) {
          if (saved[id] && saved[id].t && saved[id].t !== text) {
            // Edited: keep what it said before.
            saved[id].h = saved[id].t;
            post({ kind: 'edit', id: id, chat: chat, before: saved[id].t, after: text });
            say('archive: edited message in ' + chat);
          }
          if (!saved[id] || saved[id].t !== text) {
            saved[id] = saved[id] || {};
            saved[id].t = text;
            post({ kind: 'message', id: id, chat: chat, meta: msg.notifyName || '', text: text });
          }
        }
        if (fetchMedia && msg.mediaKey && msg.directPath && mediaTypes.indexOf(msg.type) >= 0 &&
            !(saved[id] && saved[id].f)) {
          download(msg, id, chat);
        }
      }
      var connected = false;
      function hook() {
        var store = collections();
        if (!store) { setTimeout(hook, 2000); return; }
        if (connected) { return; }
        connected = true;
        // A new message arrives encrypted ("ciphertext") and becomes text a moment
        // later, so the changes are watched as well as the arrivals.
        store.Msg.on('add', function (msg) { try { record(store, msg, true); } catch (e) {} });
        store.Msg.on('change:type', function (msg) {
          try {
            if (msg.type === 'revoked' && msg.id) {
              var id = msg.id._serialized;
              say('archive: deleted in ' + titleOf(store, msg) + (saved[id] && (saved[id].t || saved[id].f) ? ' — kept' : ' — arrived before the archive started'));
              post({ kind: 'revoked', id: id, chat: titleOf(store, msg) });
              setTimeout(scan, 400);
            } else {
              record(store, msg, true);
            }
          } catch (e) {}
        });
        store.Msg.on('change:body', function (msg) { try { record(store, msg, false); setTimeout(scan, 400); } catch (e) {} });
        store.Msg.on('change:caption', function (msg) { try { record(store, msg, false); } catch (e) {} });
        var sweep = function () {
          try { store.Msg.getModelsArray().forEach(function (msg) { record(store, msg, false); }); } catch (e) {}
        };
        sweep();
        setInterval(sweep, 15000);
        say('archive: connected to WhatsApp messages');
      }
      hook();

      // ---- On screen: put deleted and edited text back ----
      function box(className, label, lines) {
        var div = document.createElement('div');
        div.className = className;
        div.style.cssText = 'margin:4px 10px 8px;padding:6px 9px;border-left:3px solid #8e8e93;' +
          'font-size:13.5px;white-space:pre-wrap;opacity:.9;';
        var head = document.createElement('div');
        head.textContent = label;
        head.style.cssText = 'font-size:11px;opacity:.65;margin-bottom:3px;';
        div.appendChild(head);
        lines.forEach(function (line) {
          var t = document.createElement('div');
          t.textContent = line;
          div.appendChild(t);
        });
        return div;
      }
      function bubbleOf(el) {
        return el.closest('.message-in, .message-out, [role="row"], div[data-id]') || el.parentElement;
      }
      function scan() {
        var main = document.querySelector('#main') || document.body;
        var spans = main.querySelectorAll('span, div');
        for (var i = 0; i < spans.length; i++) {
          var el = spans[i];
          if (el.children.length > 2) { continue; }
          var text = (el.textContent || '').trim();
          if (!text || text.length > 40 || !deletedText.test(text)) { continue; }
          var bubble = bubbleOf(el);
          if (!bubble || bubble.querySelector('.imax-restored')) { continue; }
          var id = idOf(el);
          var item = id && saved[id];
          if (!item || (!item.t && !item.f)) { continue; }
          var lines = [];
          if (item.t) { lines.push(item.t); }
          if (item.f) { lines.push('📎 ' + __IMAX_ARCHIVE_LABEL__ + ' ' + (item.f === 'pending' ? __IMAX_PHOTO__ : item.f)); }
          bubble.appendChild(box('imax-restored', __IMAX_DELETED_LABEL__, lines));
        }
        for (var key in saved) {
          var s = saved[key];
          if (!s || !s.h) { continue; }
          var row = document.querySelector('div[data-id="' + key + '"]');
          if (row && !row.querySelector('.imax-edited')) {
            (row.querySelector('.message-in, .message-out') || row).appendChild(box('imax-edited', __IMAX_EDITED_LABEL__, [s.h]));
          }
        }
      }
      var timer = null;
      new MutationObserver(function () {
        if (timer) { return; }
        timer = setTimeout(function () { timer = null; try { scan(); } catch (e) {} }, 600);
      }).observe(document.documentElement, { childList: true, subtree: true, characterData: true });
    })();
    """
}

/// Where WhatsApp messages and photos are kept, on this Mac only:
/// ~/Library/Application Support/iMax IA/WhatsApp Archive.
final class WhatsAppArchive: NSObject, WKScriptMessageHandler {

    static let shared = WhatsAppArchive()

    let folder: URL
    private let log: URL
    private let media: URL
    /// id → text, sender line and saved file name.
    private var entries: [String: [String: String]] = [:]
    private var order: [String] = []
    private let queue = DispatchQueue(label: "imax.whatsapp.archive")

    private override init() {
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iMax IA/WhatsApp Archive", isDirectory: true)
        log = folder.appendingPathComponent("messages.jsonl")
        media = folder.appendingPathComponent("Media", isDirectory: true)
        super.init()
        try? FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        load()
    }

    private func load() {
        guard let text = try? String(contentsOf: log, encoding: .utf8) else { return }
        for line in text.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let item = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                  let id = item["id"] else { continue }
            merge(id: id, item)
        }
    }

    private func merge(id: String, _ item: [String: String]) {
        if entries[id] == nil { order.append(id) }
        var current = entries[id] ?? [:]
        for (key, value) in item where key != "id" { current[key] = value }
        entries[id] = current
    }

    /// The most recent messages, handed to the page so deleted ones can be
    /// restored even after a reload.
    func snapshotJSON() -> String {
        var compact: [String: [String: String]] = [:]
        queue.sync {
            for id in order.suffix(20_000) {
                guard let item = entries[id] else { continue }
                var small: [String: String] = [:]
                if let text = item["text"] { small["t"] = text }
                if let file = item["file"] { small["f"] = file }
                if let before = item["before"], !before.isEmpty { small["h"] = before }
                compact[id] = small
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: compact),
              let json = String(data: data, encoding: .utf8) else { return "{}" }
        return json
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let kind = body["kind"] as? String,
              let id = body["id"] as? String else { return }
        let chat = body["chat"] as? String ?? ""

        queue.async { [self] in
            switch kind {
            case "message":
                let item: [String: String] = [
                    "id": id, "chat": chat,
                    "meta": body["meta"] as? String ?? "",
                    "text": body["text"] as? String ?? "",
                    "saved": ISO8601DateFormatter().string(from: Date())
                ]
                append(item)

            case "media":
                guard let dataURL = body["data"] as? String,
                      let comma = dataURL.firstIndex(of: ","),
                      let bytes = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else { return }
                let type = body["type"] as? String ?? ""
                let ext = FileTypes.ext(forMime: type) ?? FileTypes.sniff(bytes) ?? "bin"
                let stamp = DateFormatter()
                stamp.dateFormat = "yyyy-MM-dd 'at' HH-mm-ss"
                let who = chat.isEmpty ? "WhatsApp" : String(chat.prefix(40))
                let given = (body["name"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                var base = given.isEmpty ? "\(who) \(stamp.string(from: Date())).\(ext)" : "\(who) — \(given)"
                base = base.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
                if (base as NSString).pathExtension.isEmpty { base += "." + ext }
                let stem = (base as NSString).deletingPathExtension
                let suffix = (base as NSString).pathExtension
                let place = (body["folder"] as? String) == "Status"
                    ? folder.appendingPathComponent("Status", isDirectory: true) : media
                try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                var file = place.appendingPathComponent(base)
                var index = 2
                while FileManager.default.fileExists(atPath: file.path) {
                    file = place.appendingPathComponent("\(stem) \(index).\(suffix)")
                    index += 1
                }
                guard (try? bytes.write(to: file)) != nil else { return }
                append(["id": id, "chat": chat, "file": file.lastPathComponent])

            case "edit":
                append(["id": id, "chat": chat,
                        "before": body["before"] as? String ?? "",
                        "text": body["after"] as? String ?? "",
                        "edited": ISO8601DateFormatter().string(from: Date())])

            case "revoked":
                append(["id": id, "chat": chat, "deleted": ISO8601DateFormatter().string(from: Date())])
                let kept = entries[id]?["text"] != nil || entries[id]?["file"] != nil
                if kept, let item = entries[id] {
                    // A plain list of deleted messages, easy to read in any app.
                    let when = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
                    var line = "[\(when)] \(chat)"
                    if let meta = item["meta"], !meta.isEmpty { line += " — " + meta }
                    if let text = item["text"], !text.isEmpty { line += "\n" + text }
                    if let file = item["file"] { line += "\n📎 Media/" + file }
                    line += "\n\n"
                    let list = folder.appendingPathComponent("Deleted Messages.txt")
                    if let data = line.data(using: .utf8) {
                        if let handle = try? FileHandle(forWritingTo: list) {
                            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
                        } else {
                            try? data.write(to: list)
                        }
                    }
                }
                DispatchQueue.main.async {
                    let who = chat.isEmpty ? "WhatsApp" : chat
                    ServiceStore.shared.notify(kept ? L("%@ deleted a message — iMax IA kept it.", who)
                                                    : L("%@ deleted a message.", who), seconds: 6)
                }

            default:
                break
            }
        }
    }

    private func append(_ item: [String: String]) {
        guard let id = item["id"],
              let data = try? JSONSerialization.data(withJSONObject: item) else { return }
        merge(id: id, item)
        var line = data
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: log) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: log)
        }
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
}


/// Lines the WhatsApp page writes to ~/Library/Logs/iMax IA/whatsapp.log.
final class PageLog: NSObject, WKScriptMessageHandler {
    static let shared = PageLog()
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        AppLog.whatsapp(String(describing: message.body).prefix(400).description)
    }
}
