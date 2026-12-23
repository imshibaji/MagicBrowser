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
    '/ads/',
    '/adserver/',
    '/popunder',
    '/banner_ad',
    'advertisement',
    'ad_unit',
    'adsystem',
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

    setInterval(skipAdTick, 400);
    document.addEventListener('DOMContentLoaded', ensureStyle);
  })();
  ''';
}
