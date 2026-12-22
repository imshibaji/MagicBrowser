import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Built-in Ad & Popup Blocker service for VidBrowser Pro.
/// Combines native WebView ContentBlockers, URL host filtering,
/// and cosmetic DOM cleanup script for banners/overlays.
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

  static bool shouldBlockUrl(String url) {
    final lower = url.toLowerCase();
    for (final domain in blockedDomains) {
      if (lower.contains(domain)) return true;
    }
    for (final keyword in blockedUrlKeywords) {
      if (lower.contains(keyword)) return true;
    }
    return false;
  }

  /// Native WebView content blockers (blocks requests + hides common ad boxes).
  static List<ContentBlocker> buildContentBlockers() {
    final blockers = <ContentBlocker>[];

    for (final domain in blockedDomains) {
      blockers.add(
        ContentBlocker(
          trigger: ContentBlockerTrigger(
            urlFilter: '.*${RegExp.escape(domain)}.*',
          ),
          action: ContentBlockerAction(
            type: ContentBlockerActionType.BLOCK,
          ),
        ),
      );
    }

    // Cosmetic filter to hide common ad containers
    blockers.add(
      ContentBlocker(
        trigger: ContentBlockerTrigger(urlFilter: '.*'),
        action: ContentBlockerAction(
          type: ContentBlockerActionType.CSS_DISPLAY_NONE,
          selector:
              '.adsbygoogle, ins.adsbygoogle, [id^="google_ads_"], '
              '[id^="div-gpt-ad"], .taboola-container, .outbrain-widget, '
              '.ad-banner, .ad-container, .ad-slot, .sponsored-ad, '
              'iframe[src*="doubleclick"], iframe[src*="googlesyndication"]',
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
      'iframe[src*="propellerads"]'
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
}
