import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/config/browser_engine_config.dart';

void main() {
  group('BrowserEngineConfig', () {
    test('exposes valid Brave target engines and Chromium/WebKit user agents', () {
      expect(BrowserEngineConfig.targetDesktopCefVersion, contains('Chromium'));
      expect(BrowserEngineConfig.androidChromiumUserAgent, contains('Chrome/'));
      expect(BrowserEngineConfig.windowsChromiumUserAgent, contains('Windows NT'));
      expect(BrowserEngineConfig.linuxChromiumUserAgent, contains('X11; Linux'));
      expect(BrowserEngineConfig.macOsSafariUserAgent, contains('Version/18.0'));
      expect(BrowserEngineConfig.iosWebKitUserAgent, contains('iPhone'));
    });

    test('returns non-empty active engine labels and UAs', () {
      expect(BrowserEngineConfig.braveTargetEngine.label, isNotEmpty);
      expect(BrowserEngineConfig.activeRuntimeEngine.label, isNotEmpty);
      expect(BrowserEngineConfig.desktopUserAgentForActiveEngine, isNotEmpty);
      expect(BrowserEngineConfig.mobileUserAgentForActiveEngine, isNotEmpty);
    });
  });
}
