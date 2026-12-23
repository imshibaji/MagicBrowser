/// Smart hybrid right-click context menu helper for Magic Browser:
/// - Right-clicking an `<a href>` link (when no text is selected) opens the
///   browser popup menu with **Open in New Tab**, **Open in Private Tab**, and
///   **Copy Link**.
/// - Right-clicking plain/selected text, inputs, images, or blank page leaves
///   the browser's **native** context menu intact (Copy, Cut, Paste, Select All,
///   Search, Copy/Save Image, Inspect Element) with exact text selection.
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

      const link = target.closest && target.closest('a[href]');
      const href = link ? resolveUrl(link.getAttribute('href')) : '';
      if (!href || href.startsWith('javascript:')) return;

      const now = Date.now();
      if (window.__vbLastCtxAt && (now - window.__vbLastCtxAt) < 350) {
        e.preventDefault();
        return;
      }
      window.__vbLastCtxAt = now;

      const text = (link && link.textContent ? link.textContent.trim() : '') || document.title || '';
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        e.preventDefault();
        window.flutter_inappwebview.callHandler('onContextMenuRequested', {
          type: 'link',
          href: href,
          src: '',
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
