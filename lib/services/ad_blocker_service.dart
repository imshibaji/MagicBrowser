import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Built-in Ad & Popup Blocker service for Magic Browser.
/// Combines native WebView ContentBlockers (safely excluding YouTube core
/// domains from breaking player state), URL host filtering, cosmetic DOM
/// cleanup, and Brave-style YouTube ad-slot hiding + auto-skip.
class AdBlockerService {
  static const List<String> blockedDomains = [
    'doubleclick.net',
    'googlesyndication.com',
    'googleadservices.com',
    'adservice.google.com',
    'pagead2.googlesyndication.com',
    'adsense.com',
    'adnxs.com',
    'adsrvr.org',
    'advertising.com',
    'adform.net',
    'adcolony.com',
    'admob.com',
    'taboola.com',
    'outbrain.com',
    'mgid.com',
    'revcontent.com',
    'popads.net',
    'popcash.net',
    'propellerads.com',
    'adsterra.com',
    'highperformanceformat.com',
    'exoclick.com',
    'juicyads.com',
    'trafficjunky.net',
    'clickadu.com',
    'hilltopads.net',
    'criteo.com',
    'rubiconproject.com',
    'pubmatic.com',
    'openx.net',
    'smartadserver.com',
    'scorecardresearch.com',
    'quantserve.com',
    'zedo.com',
    'media.net',
    'amazon-adsystem.com',
    'moatads.com',
  ];

  static const List<String> blockedUrlKeywords = [
    '/pagead/',
    '/adserver/',
    '/popunder',
    '/banner_ad',
    '/ad_unit/',
  ];

  /// Critical streaming/player endpoints that must NEVER be blocked
  /// (prevents YouTube "Something went wrong. Refresh or try again later").
  static const List<String> safeMediaWhitelist = [
    'googlevideo.com',
    'youtube.com/youtubei/',
    'youtube.com/api/stats/playback',
    'youtube.com/s/player/',
    'ytimg.com',
    'ggpht.com',
  ];

  static bool shouldBlockUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase();
    for (final safe in safeMediaWhitelist) {
      if (lower.contains(safe)) return false;
    }
    if (RegExp(r'\.(mp4|webm|mkv|mov|m4v|m3u8|mpd|mp3|m4a|aac|ogg|wav|flac)(\?.*|#.*)?$').hasMatch(lower)) {
      return false;
    }
    for (final domain in blockedDomains) {
      if (lower.contains(domain)) return true;
    }
    for (final keyword in blockedUrlKeywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  /// Native WebView content blockers (blocks third-party ad requests on general
  /// sites while letting YouTube handle ads via cosmetic + auto-skip so the
  /// player never throws "Something went wrong. Refresh or try again later").
  static List<ContentBlocker> buildContentBlockers() {
    final blockers = <ContentBlocker>[];

    for (final domain in blockedDomains) {
      blockers.add(
        ContentBlocker(
          trigger: ContentBlockerTrigger(
            urlFilter: '.*${RegExp.escape(domain)}.*',
            unlessTopUrl: const [
              '.*youtube\\.com.*',
              '.*youtu\\.be.*',
            ],
          ),
          action: ContentBlockerAction(
            type: ContentBlockerActionType.BLOCK,
          ),
        ),
      );
    }

    // Cosmetic filter to hide common ad containers & YouTube promo/banner slots
    blockers.add(
      ContentBlocker(
        trigger: ContentBlockerTrigger(urlFilter: '.*'),
        action: ContentBlockerAction(
          type: ContentBlockerActionType.CSS_DISPLAY_NONE,
          selector:
              '.adsbygoogle, ins.adsbygoogle, [id^="google_ads_"], '
              '[id^="div-gpt-ad"], .taboola-container, .outbrain-widget, '
              '.ad-banner, .ad-container, .ad-slot, .sponsored-ad, '
              'iframe[src*="doubleclick"], iframe[src*="googlesyndication"], '
              'ytd-ad-slot-renderer, ytd-banner-promo-renderer, '
              'ytd-display-ad-renderer, ytd-in-feed-ad-layout-renderer, '
              'ytd-promoted-video-renderer, ytd-promoted-sparkles-web-renderer, '
              'ytm-promoted-sparkles-web-renderer, ytm-companion-ad-renderer, '
              '#player-ads, .ytp-ad-overlay-container, .ytp-ad-message-container',
        ),
      ),
    );

    return blockers;
  }

  /// JavaScript cosmetic cleanup injected after page load when Ad Blocker is ON.
  static const String cosmeticCleanupJs = r'''
  (function() {
    const selectors = [
      '.adsbygoogle',
      'ins.adsbygoogle',
      '[id^="google_ads_"]',
      '[id^="div-gpt-ad"]',
      '.ad-banner',
      '.ad-container',
      '.ad-overlay',
      '.popup-ad',
      'iframe[src*="doubleclick"]',
      'iframe[src*="googlesyndication"]',
      'iframe[src*="adsterra"]',
      'iframe[src*="propellerads"]',
      'ytd-ad-slot-renderer',
      'ytd-banner-promo-renderer',
      'ytd-display-ad-renderer',
      'ytd-in-feed-ad-layout-renderer',
      'ytd-promoted-video-renderer',
      'ytm-promoted-sparkles-web-renderer',
      'ytm-companion-ad-renderer',
      '#player-ads'
    ];
    let removed = 0;
    selectors.forEach((sel) => {
      document.querySelectorAll(sel).forEach((el) => {
        el.remove();
        removed++;
      });
    });
    return removed;
  })();
  ''';

  /// Brave-style lightweight YouTube ad-cleanup script (AT_DOCUMENT_START).
  /// Hides ad banners/overlays, clicks native Skip buttons immediately, and
  /// safely mutes + speeds up active ad segments without touching seek/fetch/XHR.
  static const String youtubeAdCleanupJs = r'''
  (function() {
    if (window.__vbYtAdShieldInstalled) return;
    const host = (window.location.hostname || '').toLowerCase();
    if (!host.includes('youtube.com')) return;
    window.__vbYtAdShieldInstalled = true;

    let savedMuted = null;
    const styleId = '__vb_yt_ad_hide';
    const ensureStyle = () => {
      if (document.getElementById(styleId) || !document.head) return;
      const st = document.createElement('style');
      st.id = styleId;
      st.textContent =
        'ytd-ad-slot-renderer, ytd-banner-promo-renderer, ytd-display-ad-renderer,' +
        'ytd-in-feed-ad-layout-renderer, ytd-promoted-video-renderer,' +
        'ytd-promoted-sparkles-web-renderer, ytm-promoted-sparkles-web-renderer,' +
        'ytm-companion-ad-renderer, #player-ads, .ytp-ad-overlay-container,' +
        '.ytp-ad-message-container, ytd-statement-banner-renderer,' +
        'ytd-engagement-panel-section-list-renderer[target-id="engagement-panel-ads"]' +
        '{ display: none !important; }';
      document.head.appendChild(st);
    };

    const skipAdTick = () => {
      ensureStyle();
      const skipBtn = document.querySelector(
        '.ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-skip-ad-button, button[id^="skip-button"]'
      );
      if (skipBtn) {
        try { skipBtn.click(); } catch (e) {}
      }

      const player = document.querySelector('.html5-video-player');
      const video = document.querySelector('video.html5-main-video') || document.querySelector('video');
      if (!player || !video) return;
      if (player.classList.contains('ad-showing')) {
        if (savedMuted === null) savedMuted = video.muted;
        video.muted = true;
        if (video.playbackRate < 8) {
          try { video.playbackRate = 8; } catch (e) {}
        }
      } else if (savedMuted !== null) {
        video.muted = savedMuted;
        savedMuted = null;
        if (video.playbackRate > 2) {
          try { video.playbackRate = 1; } catch (e) {}
        }
      }
    };

    setInterval(skipAdTick, 1000);
    document.addEventListener('DOMContentLoaded', ensureStyle);
  })();
  ''';

  /// Blocks intrusive window.open popups, pop-unders, and transparent
  /// full-screen click-hijack overlays on video pages without touching
  /// legitimate HTML5 <video>/<audio> players or normal links.

  static const Set<String> _multiPartTlds = {
    'co.uk', 'org.uk', 'ac.uk', 'gov.uk',
    'com.au', 'net.au', 'org.au',
    'co.in', 'net.in', 'org.in', 'gov.in',
    'co.jp', 'ne.jp', 'or.jp',
    'com.br', 'co.nz', 'co.za', 'com.sg', 'com.hk',
  };

  /// Returns true for well-known search engines whose result links should
  /// stay allowed even when they navigate to a different domain.
  static bool isSearchEngineHost(String host) {
    final h = host.toLowerCase();
    return h.contains('google.') ||
        h.contains('search.brave.com') ||
        h.contains('duckduckgo.com') ||
        h.contains('bing.com') ||
        h.contains('search.yahoo.com') ||
        h.contains('startpage.com') ||
        h.contains('ecosia.org') ||
        h.contains('yandex.');
  }

  static String _registrableDomain(String host) {
    final cleaned = host.toLowerCase().replaceAll(RegExp(r'\.$'), '');
    final parts = cleaned.split('.').where((p) => p.isNotEmpty).toList();
    if (parts.length <= 2) return cleaned;
    final lastTwo = '${parts[parts.length - 2]}.${parts[parts.length - 1]}';
    if (_multiPartTlds.contains(lastTwo) && parts.length >= 3) {
      return '${parts[parts.length - 3]}.$lastTwo';
    }
    return lastTwo;
  }

  /// True when [currentUrl] and [targetUrl] belong to the same website/domain
  /// (exact host, subdomain, or shared registrable base domain).
  static bool isSameSiteUrl(String currentUrl, String targetUrl) {
    try {
      final curHost = Uri.parse(currentUrl).host.toLowerCase();
      final nextHost = Uri.parse(targetUrl).host.toLowerCase();
      if (curHost.isEmpty || nextHost.isEmpty) return false;
      if (curHost == nextHost) return true;
      if (nextHost.endsWith('.$curHost') || curHost.endsWith('.$nextHost')) {
        return true;
      }
      return _registrableDomain(curHost) == _registrableDomain(nextHost);
    } catch (_) {
      return false;
    }
  }

  /// True when a popup or automatic redirect from [currentUrl] to [targetUrl]
  /// targets a different website domain and should be blocked without opening
  /// a new tab (search engines are excluded).
  static bool isCrossDomainPopupBlocked(String currentUrl, String targetUrl) {
    try {
      if (!currentUrl.startsWith('http://') &&
          !currentUrl.startsWith('https://')) {
        return false;
      }
      final curHost = Uri.parse(currentUrl).host.toLowerCase();
      if (isSearchEngineHost(curHost)) return false;
      return !isSameSiteUrl(currentUrl, targetUrl);
    } catch (_) {
      return false;
    }
  }


  /// Pauses playback and stops buffering/preloading on inactive background tabs
  /// without reloading the page or losing the user's playback position.
  static const String pauseInactiveTabMediaJs = r'''
  (function() {
    try {
      window.__vbIsTabActive = false;
      const els = document.querySelectorAll('video, audio');
      for (let i = 0; i < els.length; i++) {
        const el = els[i];
        try {
          if (!el.paused && !el.ended) el.pause();
          if (el.dataset.vbOrigPreload === undefined) {
            el.dataset.vbOrigPreload = el.getAttribute('preload') || 'metadata';
          }
          el.setAttribute('preload', 'none');
          if (el.dataset.vbWasMuted === undefined) {
            el.dataset.vbWasMuted = el.muted ? '1' : '0';
          }
          el.muted = true;
        } catch (e) {}
      }
    } catch (e) {}
  })();
  ''';

  /// Restores preload and mute state on the active tab without reloading.
  static const String resumeActiveTabMediaJs = r'''
  (function() {
    try {
      window.__vbIsTabActive = true;
      const els = document.querySelectorAll('video, audio');
      for (let i = 0; i < els.length; i++) {
        const el = els[i];
        try {
          if (el.dataset.vbOrigPreload !== undefined) {
            el.setAttribute('preload', el.dataset.vbOrigPreload);
            delete el.dataset.vbOrigPreload;
          }
          if (el.dataset.vbWasMuted !== undefined) {
            el.muted = el.dataset.vbWasMuted === '1';
            delete el.dataset.vbWasMuted;
          }
        } catch (e) {}
      }
    } catch (e) {}
  })();
  ''';

  static const String popupAndRedirectShieldJs = r'''
  (function() {
    if (window.__vbPopupShieldInstalled) return;
    window.__vbPopupShieldInstalled = true;

    const adHostRe = /(doubleclick|googlesyndication|adservice|adsterra|propellerads|popads|popcash|exoclick|juicyads|trafficjunky|clickadu|hilltopads|highperformanceformat|mgid|taboola|outbrain)/i;

    // 1. Intercept window.open popups
    const origOpen = window.open;
    window.open = function(url, target, features) {
      try {
        const s = (url || '').toString();
        if (!s || s === 'about:blank' || adHostRe.test(s)) {
          return null;
        }
        // Block cross-domain ad popups (allow same-site tabs)
        const resolved = new URL(s, window.location.href);
        const curH = (window.location.hostname || '').toLowerCase();
        const nextH = (resolved.hostname || '').toLowerCase();
        const base = (h) => {
          const p = h.split('.').filter(Boolean);
          if (p.length <= 2) return h;
          const last2 = p[p.length - 2] + '.' + p[p.length - 1];
          const multi = /^(co\.uk|org\.uk|ac\.uk|gov\.uk|com\.au|net\.au|org\.au|co\.in|net\.in|org\.in|gov\.in|co\.jp|com\.br|co\.nz|co\.za)$/;
          return (multi.test(last2) && p.length >= 3) ? (p[p.length - 3] + '.' + last2) : last2;
        };
        if (curH && nextH && base(curH) !== base(nextH)) {
          return null;
        }
      } catch (e) {
        return null;
      }
      return origOpen ? origOpen.apply(this, arguments) : null;
    };

    // 2. Neutralize transparent full-screen click-hijack overlays over videos
    function removeHijackOverlays() {
      try {
        const vw = window.innerWidth || 0;
        const vh = window.innerHeight || 0;
        if (vw < 200 || vh < 200) return;
        const candidates = document.querySelectorAll('div, a, span');
        const maxCheck = Math.min(candidates.length, 300);
        for (let i = 0; i < maxCheck; i++) {
          const el = candidates[i];
          if (el.querySelector && el.querySelector('video, audio, input, textarea')) continue;
          const st = window.getComputedStyle(el);
          if (st.position !== 'fixed' && st.position !== 'absolute') continue;
          const z = parseInt(st.zIndex || '0', 10);
          if (z < 9999) continue;
          const rect = el.getBoundingClientRect();
          const coversScreen = rect.width >= vw * 0.65 && rect.height >= vh * 0.55;
          if (!coversScreen) continue;
          const op = parseFloat(st.opacity || '1');
          const bg = (st.backgroundColor || '').toLowerCase();
          const transparent = op <= 0.1 || bg === 'transparent' || bg === 'rgba(0, 0, 0, 0)';
          if (transparent) {
            el.remove();
          }
        }
      } catch (e) {}
    }

    setTimeout(removeHijackOverlays, 600);
    setTimeout(removeHijackOverlays, 2000);
    let __vbOverlayTs = 0; document.addEventListener('click', () => { const now = Date.now(); if (now - __vbOverlayTs > 1500) { __vbOverlayTs = now; setTimeout(removeHijackOverlays, 250); } }, true);
  })();
  ''';
}
