/// Intercepts right-click (`contextmenu`) events on desktop & webview pages
/// and reports exact pointer coordinates so Magic Browser can show a compact,
/// native browser-style context menu anchored at the click position.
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

  document.addEventListener('contextmenu', function(e) {
    try {
      const now = Date.now();
      if (window.__vbLastCtxAt && (now - window.__vbLastCtxAt) < 350) {
        e.preventDefault();
        return;
      }
      window.__vbLastCtxAt = now;
      const target = e.target;
      if (!target) return;
      const link = target.closest && target.closest('a[href]');
      const video = (target.tagName === 'VIDEO' ? target : (target.closest && target.closest('video')));
      const img = (target.tagName === 'IMG' ? target : (target.closest && target.closest('img')));

      const href = link ? resolveUrl(link.getAttribute('href')) : '';
      const videoSrc = video ? resolveUrl(video.currentSrc || video.src || video.getAttribute('data-src') || '') : '';
      const imgSrc = img ? resolveUrl(img.currentSrc || img.src || '') : '';
      const text = (link && link.textContent ? link.textContent.trim() : '') || document.title || '';

      let kind = 'page';
      if (video) kind = 'video';
      else if (href) kind = 'link';
      else if (imgSrc) kind = 'image';

      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        e.preventDefault();
        window.flutter_inappwebview.callHandler('onContextMenuRequested', {
          type: kind,
          href: href,
          src: videoSrc || imgSrc,
          text: text.slice(0, 120),
          pageUrl: window.location.href,
          x: e.clientX || 0,
          y: e.clientY || 0,
        });
      }
    } catch (err) {}
  }, true);
})();
''';
