/// JavaScript injected into InAppWebView to detect playable non-DRM videos
/// across Android, iOS, Windows, macOS, and Linux.
///
/// Observes:
///  1. HTML5 `<video>` and `<source>` tags (including dynamically added nodes)
///  2. `window.fetch` and `XMLHttpRequest` requests matching video MIME/ext
///  3. `performance.getEntriesByType('resource')` for streams loaded early
///  4. Same-origin `<iframe>` video elements
///
/// Intentionally skips `blob:` / EME DRM-protected streams (Widevine/FairPlay).
const String kVideoSnifferUserScript = r'''
(function() {
  if (window.__vidBrowserSnifferInstalled) return;
  window.__vidBrowserSnifferInstalled = true;

  const seenUrls = new Set();
  const videoExtRegex = /\.(mp4|webm|mkv|mov|m4v|m3u8|mpd)(\?.*|#.*)?$/i;

  function guessStreamType(url, mime) {
    const u = (url || '').toLowerCase();
    const m = (mime || '').toLowerCase();
    if (u.includes('.m3u8') || m.includes('mpegurl')) return 'hls';
    if (u.includes('.mpd') || m.includes('dash+xml')) return 'dash';
    return 'direct';
  }

  function isValidUrl(url) {
    if (!url || typeof url !== 'string') return false;
    if (url.startsWith('blob:') || url.startsWith('data:')) return false;
    return url.startsWith('http://') || url.startsWith('https://');
  }

  function reportVideo(payload) {
    if (!isValidUrl(payload.url)) return;
    if (seenUrls.has(payload.url)) return;
    seenUrls.add(payload.url);

    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onVideoDetected', payload);
      }
    } catch (e) {
      // Ignore bridge race errors
    }
  }

  function scanVideoElement(video) {
    try {
      // Skip DRM-encrypted elements
      if (video.mediaKeys) return;

      const src = video.currentSrc || video.src;
      const baseTitle = document.title || 'Web Video';
      if (isValidUrl(src)) {
        reportVideo({
          url: src,
          title: baseTitle,
          pageUrl: window.location.href,
          streamType: guessStreamType(src, ''),
          mimeType: src.toLowerCase().includes('.webm') ? 'video/webm' : 'video/mp4',
          width: video.videoWidth || null,
          height: video.videoHeight || null,
          duration: isFinite(video.duration) ? video.duration : null,
          poster: video.poster || null,
        });
      }

      const sources = video.querySelectorAll('source');
      sources.forEach((s) => {
        if (isValidUrl(s.src)) {
          reportVideo({
            url: s.src,
            title: baseTitle,
            pageUrl: window.location.href,
            streamType: guessStreamType(s.src, s.type),
            mimeType: s.type || 'video/mp4',
            width: video.videoWidth || null,
            height: video.videoHeight || null,
            duration: isFinite(video.duration) ? video.duration : null,
            poster: video.poster || null,
          });
        }
      });
    } catch (e) {}
  }

  function scanDocument(doc) {
    try {
      if (!doc || !doc.querySelectorAll) return;
      doc.querySelectorAll('video').forEach(scanVideoElement);
      doc.querySelectorAll('iframe').forEach((frame) => {
        try {
          if (frame.contentDocument) scanDocument(frame.contentDocument);
        } catch (e) {
          // Cross-origin iframe ignored safely
        }
      });
    } catch (e) {}
  }

  function scanPerformanceResources() {
    try {
      if (!window.performance || !performance.getEntriesByType) return;
      const entries = performance.getEntriesByType('resource');
      for (let i = 0; i < entries.length; i++) {
        const entry = entries[i];
        const rUrl = entry && entry.name;
        if (isValidUrl(rUrl) && videoExtRegex.test(rUrl)) {
          reportVideo({
            url: rUrl,
            title: document.title || 'Web Video',
            pageUrl: window.location.href,
            streamType: guessStreamType(rUrl, ''),
            mimeType: rUrl.toLowerCase().includes('.webm') ? 'video/webm' : 'video/mp4',
          });
        }
      }
    } catch (e) {}
  }

  function scanAll() {
    scanDocument(document);
    scanPerformanceResources();
  }

  // Listen to playback & metadata events (capture phase)
  ['loadedmetadata', 'loadeddata', 'canplay', 'play', 'playing'].forEach((evt) => {
    document.addEventListener(evt, (e) => {
      if (e.target && e.target.tagName === 'VIDEO') scanVideoElement(e.target);
    }, true);
  });

  // Observe dynamically injected <video> tags
  const observer = new MutationObserver(() => scanDocument(document));
  if (document.documentElement) {
    observer.observe(document.documentElement, { childList: true, subtree: true });
  } else {
    document.addEventListener('DOMContentLoaded', () => {
      if (document.documentElement) {
        observer.observe(document.documentElement, { childList: true, subtree: true });
      }
      scanAll();
    });
  }

  // Hook fetch()
  const origFetch = window.fetch;
  if (origFetch) {
    window.fetch = async function(...args) {
      const res = await origFetch.apply(this, args);
      try {
        const reqUrl = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || res.url;
        const ct = (res.headers && res.headers.get('content-type')) || '';
        const cl = (res.headers && res.headers.get('content-length')) || null;
        if (isValidUrl(reqUrl) && (videoExtRegex.test(reqUrl) || ct.startsWith('video/') || ct.includes('mpegurl') || ct.includes('dash+xml'))) {
          reportVideo({
            url: reqUrl,
            title: document.title || 'Web Video',
            pageUrl: window.location.href,
            streamType: guessStreamType(reqUrl, ct),
            mimeType: ct || 'video/mp4',
            contentLength: cl,
          });
        }
      } catch (e) {}
      return res;
    };
  }

  // Hook XMLHttpRequest
  const origOpen = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function(method, url, ...rest) {
    try {
      this.__vbUrl = url;
      this.addEventListener('readystatechange', function() {
        if (this.readyState === 2) {
          const fullUrl = this.responseURL || this.__vbUrl;
          const ct = this.getResponseHeader('content-type') || '';
          const cl = this.getResponseHeader('content-length') || null;
          if (isValidUrl(fullUrl) && (videoExtRegex.test(fullUrl) || ct.startsWith('video/') || ct.includes('mpegurl') || ct.includes('dash+xml'))) {
            reportVideo({
              url: fullUrl,
              title: document.title || 'Web Video',
              pageUrl: window.location.href,
              streamType: guessStreamType(fullUrl, ct),
              mimeType: ct || 'video/mp4',
              contentLength: cl,
            });
          }
        }
      });
    } catch (e) {}
    return origOpen.call(this, method, url, ...rest);
  };

  setTimeout(scanAll, 500);
  setTimeout(scanAll, 1500);
  setTimeout(scanAll, 3500);
})();
''';
