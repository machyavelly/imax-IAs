import Foundation

/// Instagram and X play videos in pieces behind a blob: address, which can't be
/// saved. Their own data, though, names the complete file — with sound — for
/// every post: Instagram's "video_versions", X's "video_info" variants. This
/// script reads that data as the site loads it, so Download to Mac and Send to
/// AI get the real video.
enum SocialVideo {

    static let captureScript = """
    (function () {
      var map = window.__imaxVideos = window.__imaxVideos || {};
      function best(list, key) {
        var pick = null;
        for (var i = 0; i < list.length; i++) {
          var v = list[i];
          if (!v || !v.url) { continue; }
          if (v.content_type && v.content_type !== 'video/mp4') { continue; }
          if (!pick || (v[key] || 0) > (pick[key] || 0)) { pick = v; }
        }
        return pick ? pick.url : null;
      }
      function scan(obj, depth) {
        if (!obj || typeof obj !== 'object' || depth > 60) { return; }
        if (Array.isArray(obj)) { for (var i = 0; i < obj.length; i++) { scan(obj[i], depth + 1); } return; }
        if (obj.video_versions && obj.video_versions.length) {
          var ig = best(obj.video_versions, 'width');
          if (ig) {
            if (obj.code) { map['ig:' + obj.code] = ig; }
            if (obj.pk) { map['ig:' + obj.pk] = ig; }
            if (obj.id) { map['ig:' + String(obj.id).split('_')[0]] = ig; }
            map['ig:last'] = ig;
          }
        }
        if (obj.video_info && obj.video_info.variants) {
          var x = best(obj.video_info.variants, 'bitrate');
          if (x) {
            if (obj.id_str) { map['x:' + obj.id_str] = x; }
            if (obj.media_key) { map['x:' + obj.media_key] = x; }
            if (obj.media_url_https) {
              var m = obj.media_url_https.match(/(\\d{6,})/);
              if (m) { map['x:' + m[1]] = x; }
            }
          }
        }
        for (var key in obj) {
          if (Object.prototype.hasOwnProperty.call(obj, key)) {
            var value = obj[key];
            if (value && typeof value === 'object') { scan(value, depth + 1); }
          }
        }
      }
      function take(text) {
        if (!text || typeof text !== 'string') { return; }
        if (text.indexOf('video_versions') < 0 && text.indexOf('video_info') < 0) { return; }
        var start = text.indexOf('{');
        var first = text.indexOf('[');
        if (first >= 0 && (start < 0 || first < start)) { start = first; }
        if (start < 0) { return; }
        try { scan(JSON.parse(text.slice(start)), 0); return; } catch (e) {}
        // Some responses hold several JSON documents, one per line.
        text.split('\\n').forEach(function (line) {
          var s = line.indexOf('{');
          if (s >= 0 && line.indexOf('video_') >= 0) { try { scan(JSON.parse(line.slice(s)), 0); } catch (e) {} }
        });
      }
      var originalFetch = window.fetch;
      if (originalFetch) {
        window.fetch = function () {
          return originalFetch.apply(this, arguments).then(function (response) {
            try {
              var type = (response.headers.get('content-type') || '').toLowerCase();
              if (!/^(image|video|audio|font)\\//.test(type)) {
                response.clone().text().then(take).catch(function () {});
              }
            } catch (e) {}
            return response;
          });
        };
      }
      var send = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.send = function () {
        this.addEventListener('load', function () {
          try { if (this.responseType === '' || this.responseType === 'text') { take(this.responseText); } } catch (e) {}
        });
        return send.apply(this, arguments);
      };
      function scanPage() {
        var scripts = document.querySelectorAll('script[type="application/json"], script:not([src])');
        for (var i = 0; i < scripts.length; i++) { take(scripts[i].textContent); }
      }
      document.addEventListener('DOMContentLoaded', scanPage);
      window.addEventListener('load', scanPage);
    })();
    """
}
