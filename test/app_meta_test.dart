import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/config/app_meta.dart';
import 'package:magic_browser/services/auto_update_service.dart';

void main() {
  test('AppMeta package, repo, and branding are configured correctly', () {
    expect(AppMeta.appName, 'Magic Browser');
    expect(AppMeta.packageName, 'com.shibaji.magic');
    expect(AppMeta.githubRepo, 'imshibaji/MagicBrowser');
    expect(AppMeta.version, '1.0.23');
  });

  test('AutoUpdateService semantic version comparison works', () {
    expect(AutoUpdateService.isNewerVersion('1.0.23', 'v1.0.24'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.23', '1.1.0'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.23', '2.0.0'), isTrue);
    expect(AutoUpdateService.isNewerVersion('1.0.23', '1.0.23'), isFalse);
    expect(AutoUpdateService.isNewerVersion('1.0.23', '1.0.22'), isFalse);
  });
}
