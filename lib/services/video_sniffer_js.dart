/// JavaScript injected into InAppWebView to detect playable non-DRM videos
/// across Android, iOS, Windows, macOS, and Linux, AND to isolate the active
/// video player during Android Picture-in-Picture (PiP).
///
/// Observes:
///  1. HTML5 `<video>`, `<source>`, lazy `data-src`/`data-video` attributes
///  2. `<meta property="og:video*">` & direct `<a href="*.mp4|webm|m3u8">` links
///  3. `window.fetch` and `XMLHttpRequest` requests matching video MIME/ext
///  4. `performance.getEntriesByType('resource')` for streams loaded early
///  5. Same-origin `<iframe>` video elements
///
/// Intentionally skips `blob:` / EME DRM-protected streams (Widevine/FairPlay)
/// and reports them once via `onDrmDetected` so the UI can explain, instead
/// of silently hiding them, that they cannot be downloaded as plain files.
const String kVideoSnifferUserScript = r'''
(function() {
  if (window.__vidBrowserSnifferInstalled) return;
  window.__vidBrowserSnifferInstalled = true;

  const reportedMeta = new Map();
  let drmReported = false;
  const videoExtRegex = /\.(mp4|webm|mkv|mov|m4v|m3u8|mpd|mp3|m4a|aac|ogg|wav|flac)(\?.*|#.*)?$/i;

  function reportDrm(video) {
    if (drmReported) return;
    drmReported = true;
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onDrmDetected', {
          title: document.title || 'Protected video',
          pageUrl: window.location.href,
          isPlaying: !video.paused,
        });
      }
    } catch (e) {}
  }

  function guessMimeType(url, mime, fallback) {
    const m = (mime || '').trim();
    if (m) return m;
    const u = (url || '').toLowerCase();
    if (u.includes('.mp3')) return 'audio/mpeg';
    if (u.includes('.m4a')) return 'audio/mp4';
    if (u.includes('.aac')) return 'audio/aac';
    if (u.includes('.ogg')) return 'audio/ogg';
    if (u.includes('.wav')) return 'audio/wav';
    if (u.includes('.flac')) return 'audio/flac';
    if (u.includes('.webm')) return 'video/webm';
    return fallback || 'video/mp4';
  }

  function guessStreamType(url, mime) {
    const u = (url || '').toLowerCase();
    const m = (mime || '').toLowerCase();
    if (u.includes('.m3u8') || m.includes('mpegurl')) return 'hls';
    if (u.includes('.mpd') || m.includes('dash+xml')) return 'dash';
    return 'direct';
  }

  function resolveUrl(raw) {
    if (!raw || typeof raw !== 'string') return '';
    try {
      return new URL(raw, window.location.href).href;
    } catch (e) {
      return raw;
    }
  }

  function isValidUrl(url) {
    if (!url || typeof url !== 'string') return false;
    if (url.startsWith('blob:') || url.startsWith('data:')) return false;
    return url.startsWith('http://') || url.startsWith('https://');
  }

  function reportVideo(payload) {
    const resolved = resolveUrl(payload.url);
    if (!isValidUrl(resolved)) return;
    payload.url = resolved;

    const prev = reportedMeta.get(resolved);
    const hasNewSize = payload.width && payload.height && (!prev || !prev.width || !prev.height);
    const hasNewDur = payload.duration && isFinite(payload.duration) && payload.duration > 0 && (!prev || !prev.duration);
    const hasNewPoster = payload.poster && (!prev || !prev.poster);
    if (prev && !hasNewSize && !hasNewDur && !hasNewPoster) return;
    reportedMeta.set(resolved, {
      width: payload.width || (prev && prev.width) || 0,
      height: payload.height || (prev && prev.height) || 0,
      duration: payload.duration || (prev && prev.duration) || 0,
      poster: payload.poster || (prev && prev.poster) || null,
    });

    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onVideoDetected', payload);
      }
    } catch (e) {}
  }

  function getFallbackPoster() {
    try {
      const m = document.querySelector(
        'meta[property="og:image"], meta[property="og:image:secure_url"], meta[name="twitter:image"], meta[name="twitter:image:src"], link[rel="image_src"]'
      );
      const val = m && (m.getAttribute('content') || m.getAttribute('href'));
      return val ? resolveUrl(val) : null;
    } catch (e) {
      return null;
    }
  }

  function captureVideoPoster(video) {
    try {
      if (video.poster) return resolveUrl(video.poster);
      if (video.parentElement) {
        const img = video.parentElement.querySelector('img[src]');
        if (img && img.src && img.src.startsWith('http')) return resolveUrl(img.src);
      }
      if (video.readyState >= 2 && video.videoWidth > 0 && video.videoHeight > 0) {
        const canvas = document.createElement('canvas');
        const tw = Math.min(240, video.videoWidth);
        const th = Math.max(1, Math.round((video.videoHeight / video.videoWidth) * tw));
        canvas.width = tw;
        canvas.height = th;
        const ctx = canvas.getContext('2d');
        if (ctx) {
          ctx.drawImage(video, 0, 0, tw, th);
          const dataUrl = canvas.toDataURL('image/jpeg', 0.55);
          if (dataUrl && dataUrl.length < 60000) return dataUrl;
        }
      }
    } catch (e) {
      // Cross-origin tainted canvas — fall back safely to page metadata.
    }
    return getFallbackPoster();
  }

  function scanVideoElement(video) {
    try {
      if (video.mediaKeys) { reportDrm(video); return; }
      const baseTitle = document.title || 'Web Video';
      const w = video.videoWidth || null;
      const h = video.videoHeight || null;
      const dur = isFinite(video.duration) ? video.duration : null;
      const poster = captureVideoPoster(video);

      const candidates = [
        video.currentSrc,
        video.src,
        video.getAttribute('data-src'),
        video.getAttribute('data-video'),
        video.getAttribute('data-video-url'),
      ];
      candidates.forEach((raw) => {
        const u = resolveUrl(raw);
        if (isValidUrl(u)) {
          reportVideo({
            url: u,
            title: baseTitle,
            pageUrl: window.location.href,
            streamType: guessStreamType(u, ''),
            mimeType: u.toLowerCase().includes('.webm') ? 'video/webm' : 'video/mp4',
            width: w,
            height: h,
            duration: dur,
            poster: poster,
          });
        }
      });

      video.querySelectorAll('source').forEach((s) => {
        const u = resolveUrl(s.src || s.getAttribute('data-src'));
        if (isValidUrl(u)) {
          reportVideo({
            url: u,
            title: baseTitle,
            pageUrl: window.location.href,
            streamType: guessStreamType(u, s.type),
            mimeType: s.type || 'video/mp4',
            width: w,
            height: h,
            duration: dur,
            poster: poster,
          });
        }
      });
    } catch (e) {}
  }

  function scanMetaAndLinks(doc) {
    try {
      const baseTitle = document.title || 'Web Video';
      doc.querySelectorAll(
        'meta[property="og:video"], meta[property="og:video:url"], meta[property="og:video:secure_url"], meta[name="twitter:player:stream"]'
      ).forEach((m) => {
        const u = resolveUrl(m.getAttribute('content'));
        if (isValidUrl(u) && videoExtRegex.test(u)) {
          reportVideo({
            url: u,
            title: baseTitle,
            pageUrl: window.location.href,
            streamType: guessStreamType(u, ''),
            mimeType: 'video/mp4',
          });
        }
      });

      const allLinks = doc.querySelectorAll('a[href]');
      const linkLimit = Math.min(allLinks.length, 400);
      for (let li = 0; li < linkLimit; li++) {
        const a = allLinks[li];
        const href = resolveUrl(a.getAttribute('href'));
        if (isValidUrl(href) && videoExtRegex.test(href)) {
          reportVideo({
            url: href,
            title: (a.textContent && a.textContent.trim()) || baseTitle,
            pageUrl: window.location.href,
            streamType: guessStreamType(href, ''),
            mimeType: guessMimeType(href, '', 'video/mp4'),
          });
        }
      }
    } catch (e) {}
  }

  function scanDocument(doc) {
    try {
      if (!doc || !doc.querySelectorAll) return;
      doc.querySelectorAll('video').forEach(scanVideoElement);
      doc.querySelectorAll('audio').forEach((audio) => {
        try {
          const baseTitle = document.title || 'Web Audio';
          const dur = isFinite(audio.duration) ? audio.duration : null;
          const srcs = [audio.currentSrc, audio.src, audio.getAttribute('data-src')];
          srcs.forEach((raw) => {
            const u = resolveUrl(raw);
            if (isValidUrl(u)) {
              reportVideo({
                url: u,
                title: baseTitle,
                pageUrl: window.location.href,
                streamType: guessStreamType(u, ''),
                mimeType: guessMimeType(u, '', 'audio/mpeg'),
                duration: dur,
              });
            }
          });
          audio.querySelectorAll('source').forEach((srcEl) => {
            const u = resolveUrl(srcEl.src || srcEl.getAttribute('data-src'));
            if (isValidUrl(u)) {
              reportVideo({
                url: u,
                title: baseTitle,
                pageUrl: window.location.href,
                streamType: guessStreamType(u, srcEl.type),
                mimeType: guessMimeType(u, srcEl.type, 'audio/mpeg'),
                duration: dur,
              });
            }
          });
        } catch (e) {}
      });
      scanMetaAndLinks(doc);
      doc.querySelectorAll('iframe').forEach((frame) => {
        try {
          if (frame.contentDocument) scanDocument(frame.contentDocument);
        } catch (e) {}
      });
    } catch (e) {}
  }

  function scanPerformanceResources() {
    try {
      if (!window.performance || !performance.getEntriesByType) return;
      const entries = performance.getEntriesByType('resource');
      for (let i = 0; i < entries.length; i++) {
        const entry = entries[i];
        const rUrl = resolveUrl(entry && entry.name);
        if (isValidUrl(rUrl) && videoExtRegex.test(rUrl)) {
          reportVideo({
            url: rUrl,
            title: document.title || 'Web Video',
            pageUrl: window.location.href,
            streamType: guessStreamType(rUrl, ''),
            mimeType: guessMimeType(rUrl, '', 'video/mp4'),
          });
        }
      }
    } catch (e) {}
  }

  function scanAll() {
    scanDocument(document);
    scanPerformanceResources();
  }

  // Expose manual re-scan for Flutter Download button
  window.__vidBrowserScanNow = function() {
    scanAll();
    return reportedMeta.size;
  };

  // Find ONLY an actively playing <video> element (never triggers on normal webpages)
  function findActiveVideo() {
    const videos = Array.from(document.querySelectorAll('video'));
    if (!videos.length) return null;
    const playing = videos.filter(
      (v) => !v.paused && !v.ended && v.readyState >= 2 && v.currentTime > 0
    );
    if (!playing.length) return null;
    let best = playing[0];
    let bestArea = 0;
    for (const v of playing) {
      const rect = v.getBoundingClientRect();
      const area = rect.width * rect.height;
      if (area >= bestArea) {
        bestArea = area;
        best = v;
      }
    }
    return best;
  }

  function notifyPlaybackState() {
    try {
      const active = findActiveVideo();
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        window.flutter_inappwebview.callHandler('onVideoPlaybackChanged', {
          isPlaying: !!active,
          width: active ? (active.videoWidth || Math.round(active.getBoundingClientRect().width) || 16) : 0,
          height: active ? (active.videoHeight || Math.round(active.getBoundingClientRect().height) || 9) : 0,
        });
      }
    } catch (e) {}
  }

  window.__vidBrowserGetActiveVideo = function() {
    const v = findActiveVideo();
    if (!v) return null;
    const rect = v.getBoundingClientRect();
    const w = v.videoWidth || Math.round(rect.width) || 16;
    const h = v.videoHeight || Math.round(rect.height) || 9;
    return {
      width: w,
      height: h,
      isPlaying: !v.paused && !v.ended,
      src: v.currentSrc || v.src || '',
    };
  };

  window.__vidBrowserEnterVideoPip = function() {
    const v = findActiveVideo();
    if (!v) return null;
    if (window.__vbPipSavedStyle) {
      window.__vidBrowserExitVideoPip();
    }
    window.__vbPipVideoEl = v;
    window.__vbPipSavedStyle = v.getAttribute('style') || '';
    window.__vbPipSavedOverflow = document.documentElement.style.overflow || '';
    window.__vbPipSavedBodyOverflow = document.body ? (document.body.style.overflow || '') : '';
    document.documentElement.style.overflow = 'hidden';
    if (document.body) document.body.style.overflow = 'hidden';
    let backdrop = document.getElementById('__vb_pip_backdrop');
    if (!backdrop) {
      backdrop = document.createElement('div');
      backdrop.id = '__vb_pip_backdrop';
      backdrop.setAttribute(
        'style',
        'position:fixed !important; inset:0 !important; width:100vw !important; height:100vh !important; background:#000 !important; z-index:2147483646 !important;'
      );
      document.documentElement.appendChild(backdrop);
    }
    v.setAttribute(
      'style',
      'position:fixed !important; top:0 !important; left:0 !important; ' +
      'width:100vw !important; height:100vh !important; ' +
      'max-width:none !important; max-height:none !important; ' +
      'margin:0 !important; padding:0 !important; ' +
      'object-fit:contain !important; background:#000 !important; ' +
      'z-index:2147483647 !important;'
    );
    const rect = v.getBoundingClientRect();
    return {
      width: v.videoWidth || Math.round(rect.width) || 16,
      height: v.videoHeight || Math.round(rect.height) || 9,
    };
  };

  window.__vidBrowserExitVideoPip = function() {
    try {
      const v = window.__vbPipVideoEl;
      if (v) {
        if (window.__vbPipSavedStyle) {
          v.setAttribute('style', window.__vbPipSavedStyle);
        } else {
          v.removeAttribute('style');
        }
      }
      document.documentElement.style.overflow = window.__vbPipSavedOverflow || '';
      const backdrop = document.getElementById('__vb_pip_backdrop');
      if (backdrop) backdrop.remove();
      if (document.body) {
        document.body.style.overflow = window.__vbPipSavedBodyOverflow || '';
      }
    } catch (e) {}
    window.__vbPipVideoEl = null;
    window.__vbPipSavedStyle = null;
  };

  ['loadedmetadata', 'loadeddata', 'canplay', 'play', 'playing', 'pause', 'ended', 'emptied', 'resize'].forEach((evt) => {
    document.addEventListener(evt, (e) => {
      if (e.target && e.target.tagName === 'VIDEO') {
        scanVideoElement(e.target);
        notifyPlaybackState();
      }
    }, true);
  });

  let __vbScanTimer = null;
  const observer = new MutationObserver(() => {
    if (__vbScanTimer) return;
    __vbScanTimer = setTimeout(() => {
      __vbScanTimer = null;
      scanDocument(document);
    }, 850);
  });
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

  const __vbIsYouTubeHost = (window.location.hostname || "").toLowerCase().includes("youtube.com");
  const origFetch = window.fetch;
  if (origFetch && !__vbIsYouTubeHost) {
    window.fetch = async function(...args) {
      const res = await origFetch.apply(this, args);
      try {
        const reqUrl = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || res.url;
        const ct = (res.headers && res.headers.get('content-type')) || '';
        const cl = (res.headers && res.headers.get('content-length')) || null;
        if (isValidUrl(resolveUrl(reqUrl)) && (videoExtRegex.test(reqUrl) || ct.startsWith('video/') || ct.startsWith('audio/') || ct.includes('mpegurl') || ct.includes('dash+xml'))) {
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

  const origOpen = XMLHttpRequest.prototype.open;
  if (!__vbIsYouTubeHost) {
  XMLHttpRequest.prototype.open = function(method, url, ...rest) {
    try {
      this.__vbUrl = url;
      this.addEventListener('readystatechange', function() {
        if (this.readyState === 2) {
          const fullUrl = resolveUrl(this.responseURL || this.__vbUrl);
          const ct = this.getResponseHeader('content-type') || '';
          const cl = this.getResponseHeader('content-length') || null;
          if (isValidUrl(fullUrl) && (videoExtRegex.test(fullUrl) || ct.startsWith('video/') || ct.startsWith('audio/') || ct.includes('mpegurl') || ct.includes('dash+xml'))) {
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
  }

  setTimeout(scanAll, 500);
  setTimeout(scanAll, 1500);
  setTimeout(scanAll, 3500);
})();
''';
