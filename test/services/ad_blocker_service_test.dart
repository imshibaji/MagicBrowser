import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/ad_blocker_service.dart';

void main() {
  group('AdBlockerService', () {
    test('blocks known ad and tracking domains', () {
      expect(
        AdBlockerService.shouldBlockUrl('https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js'),
        isTrue,
      );
      expect(
        AdBlockerService.shouldBlockUrl('https://doubleclick.net/pixel'),
        isTrue,
      );
    });

    test('never blocks YouTube core playback or media whitelist URLs', () {
      expect(
        AdBlockerService.shouldBlockUrl('https://rr1---sn-abc.googlevideo.com/videoplayback?ads=1'),
        isFalse,
      );
      expect(
        AdBlockerService.shouldBlockUrl('https://www.youtube.com/youtubei/v1/player'),
        isFalse,
      );
      expect(
        AdBlockerService.shouldBlockUrl('https://i.ytimg.com/vi/abc/hqdefault.jpg'),
        isFalse,
      );
    });

    test('does not block regular websites or media URLs', () {
      expect(AdBlockerService.shouldBlockUrl('https://example.com/index.html'), isFalse);
      expect(AdBlockerService.shouldBlockUrl('https://cdn.example.org/video.mp4'), isFalse);
      expect(AdBlockerService.shouldBlockUrl(''), isFalse);
    });

    test('builds ContentBlocker rules and YouTube ad-cleanup script', () {
      final rules = AdBlockerService.buildContentBlockers();
      expect(rules, isNotEmpty);
      expect(AdBlockerService.blockedDomains, isNotEmpty);
      expect(AdBlockerService.blockedUrlKeywords, isNotEmpty);
      expect(AdBlockerService.cosmeticCleanupJs, isNotEmpty);
      expect(AdBlockerService.youtubeAdCleanupJs, contains('ytp-ad-skip-button'));
      expect(AdBlockerService.youtubeAdCleanupJs, contains('ad-showing'));
    });
  });
}
