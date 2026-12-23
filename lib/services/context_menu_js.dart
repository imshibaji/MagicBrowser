/// Smart hybrid context menu & touch target resolver for Magic Browser:
/// - Tracks the exact parent `<a href>` and media `src` separately so tapping
///   "Open link in new tab" on a linked thumbnail/icon ALWAYS opens the link
///   URL (`href`), never the thumbnail image (`src`).
/// - Exposes `window.__vbGetLastTouchTarget()` for mobile `onLongPressHitTestResult`.
/// - Keeps native browser right-click menus & exact text selection intact
///   whenever text is selected or on plain text/inputs/blank page.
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

  function extractTargetInfo(target, x, y) {
    if (!target) return null;
    const tag = (target.tagName || '').toUpperCase();
    const link = target.closest && target.closest('a[href]');
    const img = tag === 'IMG' ? target : (target.closest && target.closest('img'));
    const video = tag === 'VIDEO' ? target : (target.closest && target.closest('video'));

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
  ['touchstart', 'pointerdown'].forEach(function(evtName) {
    document.addEventListener(evtName, function(e) {
      try {
        const pt = (e.touches && e.touches[0]) ? e.touches[0] : e;
        window.__vbLastTouchInfo = extractTargetInfo(e.target, pt.clientX, pt.clientY);
      } catch (err) {}
    }, { capture: true, passive: true });
  });

  window.__vbGetLastTouchTarget = function() {
    return window.__vbLastTouchInfo || null;
  };

  document.addEventListener('contextmenu', function(e) {
    try {
      const sel = window.getSelection ? window.getSelection().toString().trim() : '';
      // If user has text selected, ALWAYS keep native browser Copy/Search menu
      if (sel.length > 0) return;

      const target = e.target;
      if (!target) return;
      const tag = (target.tagName || '').toUpperCase();
      // Keep native menu on inputs / textareas / contenteditable
      if (tag === 'INPUT' || tag === 'TEXTAREA' || target.isContentEditable) return;

      const info = extractTargetInfo(target, e.clientX, e.clientY);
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
