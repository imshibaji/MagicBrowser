import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/config/app_meta.dart';
import 'package:magic_browser/services/auto_update_service.dart';

void main() {
  test('AppMeta package, repo, and branding are configured correctly', () {
    expect(AppMeta.appName, 'Magic Browser');
    expect(AppMeta.packageName, 'com.shibaji.magic');
    expect(AppMeta.githubRepo, 'imshibaji/MagicBrowser');
    expect(AppMeta.version, '1.0.13');
  });

  test('AutoUpdateService semantic version comparison works', () {
    expect(AutoUpdateService.isNewerVersion('1.0.13', 'v1.0.14'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.13', '1.1.0'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.13', '2.0.0'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.13', '1.0.13'), isFalse);
    expect(AutoUpdateService.isNewerVersion('1.0.13', '1.0.12'), isFalse);
  });
}
