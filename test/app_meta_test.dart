import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/config/app_meta.dart';
import 'package:magic_browser/services/auto_update_service.dart';

void main() {
  group('AppMeta', () {
    test('package, repo, and branding are configured correctly', () {
      expect(AppMeta.appName, 'Magic Browser');
      expect(AppMeta.packageName, 'com.shibaji.magic');
      expect(AppMeta.githubRepo, 'imshibaji/MagicBrowser');
      expect(AppMeta.version, '1.0.51');
      expect(AppMeta.buildNumber, 52);
      expect(AppMeta.fullVersion, 'v1.0.51+52');
      expect(AppMeta.homeUrl, startsWith('https://'));
      expect(AppMeta.userAgentMobile, isNotEmpty);
    });
  });

  group('AutoUpdateService', () {
    test('semantic version comparison works across major, minor, patch', () {
      expect(AutoUpdateService.isNewerVersion('1.0.39', 'v1.0.51'), isTrue);
      expect(AutoUpdateService.isNewerVersion('1.0.51', '1.1.0'), isTrue);
      expect(AutoUpdateService.isNewerVersion('1.0.51', '2.0.0'), isTrue);
      expect(AutoUpdateService.isNewerVersion('1.0.51', '1.0.51'), isFalse);
      expect(AutoUpdateService.isNewerVersion('1.0.51', '1.0.38'), isFalse);
    });

    test('formatFriendlyError returns readable non-empty message', () {
      final msg = AutoUpdateService.formatFriendlyError(
        Exception('SocketException: Network unreachable'),
      );
      expect(msg, isNotEmpty);
    });

    test('UpdateInfo stores metadata cleanly', () {
      const info = UpdateInfo(
        latestVersion: '1.0.51',
        tagName: 'v1.0.51',
        releaseNotes: 'Performance improvements',
        releasePageUrl: 'https://github.com/imshibaji/MagicBrowser/releases',
        assetName: 'MagicBrowser-Android-v1.0.42-arm64-v8a.apk',
        assetDownloadUrl: 'https://example.com/app.apk',
        assetSizeBytes: 25 * 1024 * 1024,
      );
      expect(info.latestVersion, '1.0.51');
      expect(info.tagName, 'v1.0.51');
      expect(info.assetName, endsWith('.apk'));
      expect(info.assetSizeBytes, greaterThan(0));
    });
  });
}
