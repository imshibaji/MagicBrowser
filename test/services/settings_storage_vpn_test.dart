import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/browser_settings_service.dart';
import 'package:magic_browser/services/browser_storage_service.dart';
import 'package:magic_browser/services/download_manager.dart';
import 'package:magic_browser/services/vpn_service.dart';

void main() {
  group('SearchEngine & BrowserSettingsService', () {
    test('SearchEngine.fromName falls back to Brave', () {
      expect(SearchEngine.fromName('google'), SearchEngine.google);
      expect(SearchEngine.fromName('duckduckgo'), SearchEngine.duckduckgo);
      expect(SearchEngine.fromName('unknown_engine'), SearchEngine.brave);
      expect(SearchEngine.fromName(null), SearchEngine.brave);
    });

    test('BrowserSettingsService has secure Brave-style defaults', () {
      final settings = BrowserSettingsService();
      expect(settings.themeMode, ThemeMode.system);
      expect(settings.adBlockEnabled, isTrue);
      expect(settings.blockPopups, isTrue);
      expect(settings.httpsOnly, isTrue);
      expect(settings.backgroundPlayEnabled, isTrue);
      expect(settings.autoPipOnMinimize, isTrue);
      expect(settings.defaultDownloadResolution, 'original');
      expect(settings.vpnScope, 'browserOnly');
      expect(settings.vpnProtocol, 'socks5');
    });
  });

  group('BrowserStorageService models', () {
    test('BookmarkItem round-trips JSON cleanly', () {
      final now = DateTime.utc(2026, 12, 23);
      final bm = BookmarkItem(title: 'Example', url: 'https://example.com', createdAt: now);
      final restored = BookmarkItem.fromJson(bm.toJson());
      expect(restored.title, 'Example');
      expect(restored.url, 'https://example.com');
      expect(restored.createdAt.toUtc(), now);
    });

    test('SavedTabItem and SavedTabSession preserve fields', () {
      const tab = SavedTabItem(id: 'tab-1', url: 'https://example.com', title: 'Ex');
      final restored = SavedTabItem.fromJson(tab.toJson());
      expect(restored.id, 'tab-1');
      expect(restored.url, 'https://example.com');
      expect(restored.title, 'Ex');

      final session = SavedTabSession(tabs: const [tab], activeIndex: 0);
      expect(session.tabs.length, 1);
      expect(session.activeIndex, 0);
    });
  });

  group('VpnService enums & defaults', () {
    test('enums expose non-empty labels', () {
      for (final s in VpnConnectionState.values) {
        expect(s.label, isNotEmpty);
      }
      for (final scope in VpnScope.values) {
        expect(scope.label, isNotEmpty);
        expect(scope.description, isNotEmpty);
      }
      for (final proto in VpnProtocol.values) {
        expect(proto.label, isNotEmpty);
      }
    });
  });

  group('DownloadManager', () {
    test('defaults to 3 concurrent downloads and clamps range 1..4', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final dm = DownloadManager();
      expect(dm.maxConcurrentDownloads, 3);
      dm.setMaxConcurrentDownloads(10);
      expect(dm.maxConcurrentDownloads, 4);
      dm.setMaxConcurrentDownloads(0);
      expect(dm.maxConcurrentDownloads, 1);
      dm.setMaxConcurrentDownloads(3);
      expect(dm.maxConcurrentDownloads, 3);
      expect(dm.tasks, isEmpty);
      expect(dm.completedTasks, isEmpty);
    });
  });
}
