/// Cross-platform (macOS, Windows, Linux, Android, iOS) smart context menu
/// & touch/pointer resolver for Magic Browser:
/// - Normalizes Text/SVG nodes via `parentElement` so `closest('a[href]')`
///   works reliably on macOS WKWebView, Windows WebView2, Linux WebKitGTK,
///   Android Chromium, and iOS WebKit.
/// - Strictly separates anchor `href` from image/video `src`.
/// - Keeps native browser Copy/Cut/Paste/Select All/Inspect when text is
///   selected or on inputs/blank page.
const String kContextMenuUserScript = r'''
(function() {
  if (window.__vbContextMenuInstalled) return;
  window.__vbContextMenuInstalled = true;

  function resolveUrl(raw) {
    if (!raw || typeof raw !== 'string') return '';
    try {
      return new URL(raw, window.location.href).href;
    } catch (e) {
      return raw;
    }
  }
  window.__vbResolveUrl = resolveUrl;

  function normalizeElement(node) {
    if (!node) return null;
    if (node.nodeType === 1) return node;
    return node.parentElement || null;
  }

  function extractTargetInfo(rawTarget, x, y) {
    const el = normalizeElement(rawTarget);
    if (!el) return null;
    const tag = (el.tagName || '').toUpperCase();
    const link = el.closest ? el.closest('a[href]') : null;
    const img = tag === 'IMG' ? el : (el.closest ? el.closest('img') : null);
    const video = tag === 'VIDEO' ? el : (el.closest ? el.closest('video') : null);

    const rawHref = link ? (link.getAttribute('href') || '') : '';
    const href = (rawHref && !rawHref.trim().toLowerCase().startsWith('javascript:'))
      ? resolveUrl(rawHref)
      : '';
    const imgSrc = img ? resolveUrl(img.currentSrc || img.src || img.getAttribute('data-src') || '') : '';
    const videoSrc = video ? resolveUrl(video.currentSrc || video.src || video.getAttribute('data-src') || '') : '';
    const text = (link && link.textContent ? link.textContent.trim() : '') ||
                 (img && img.alt ? img.alt.trim() : '') ||
                 document.title || '';

    let kind = 'page';
    if (video && videoSrc) kind = 'video';
    else if (href) kind = imgSrc ? 'image_link' : 'link';
    else if (imgSrc) kind = 'image';

    return {
      type: kind,
      href: href,
      src: videoSrc || imgSrc,
      isImage: Boolean(imgSrc && !videoSrc),
      text: text.slice(0, 120),
      pageUrl: window.location.href,
      x: x || 0,
      y: y || 0,
    };
  }

  window.__vbLastTouchInfo = null;
  ['touchstart', 'pointerdown', 'mousedown'].forEach(function(evtName) {
    window.addEventListener(evtName, function(e) {
      try {
        const pt = (e.touches && e.touches[0]) ? e.touches[0] : e;
        window.__vbLastTouchInfo = extractTargetInfo(e.target, pt.clientX, pt.clientY);
      } catch (err) {}
    }, { capture: true, passive: true });
  });

  window.__vbGetLastTouchTarget = function() {
    return window.__vbLastTouchInfo || null;
  };

  window.addEventListener('contextmenu', function(e) {
    try {
      const sel = window.getSelection ? window.getSelection().toString().trim() : '';
      // Keep native Copy/Search menu when text is selected
      if (sel.length > 0) return;

      const el = normalizeElement(e.target);
      if (!el) return;
      const tag = (el.tagName || '').toUpperCase();
      if (tag === 'INPUT' || tag === 'TEXTAREA' || el.isContentEditable) return;

      const info = extractTargetInfo(el, e.clientX, e.clientY) || window.__vbLastTouchInfo;
      if (!info || (!info.href && !info.src)) return;

      const now = Date.now();
      if (window.__vbLastCtxAt && (now - window.__vbLastCtxAt) < 350) {
        e.preventDefault();
        return;
      }
      window.__vbLastCtxAt = now;

      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        e.preventDefault();
        window.flutter_inappwebview.callHandler('onContextMenuRequested', info);
      }
    } catch (err) {}
  }, true);
})();
''';
