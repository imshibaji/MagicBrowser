import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Canonical browser engine taxonomy matching Brave Browser's per-platform stack:
/// - Desktop (Windows, macOS, Linux) & Android: Chromium (Blink + V8)
/// - iOS / iPadOS: Apple WebKit
enum TargetWebEngine {
  chromiumBlink('Chromium (Blink + V8)'),
  appleWebKit('Apple WebKit');

  final String label;
  const TargetWebEngine(this.label);
}

/// Active rendering backend configuration used by Magic Browser.
/// Currently ships with `flutter_inappwebview` (zero-bloat OS WebView) while
/// exposing Brave-parity OS User-Agents and target CEF Chromium metadata so
/// desktop targets can switch to `webview_cef` / `flutter_chromium_webview`
/// (Chromium 149 / CEF 149) cleanly behind one abstraction.
class BrowserEngineConfig {
  BrowserEngineConfig._();

  static const String targetDesktopCefVersion = 'Chromium 149 (CEF 149)';
  static const bool cefDesktopEnabled = false;

  static const String androidChromiumUserAgent =
      'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const String windowsChromiumUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const String linuxChromiumUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const String macOsSafariUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_7) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.0 Safari/605.1.15';

  static const String iosWebKitUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1';

  /// Target engine matching Brave Browser on each platform.
  static TargetWebEngine get braveTargetEngine {
    if (kIsWeb) return TargetWebEngine.chromiumBlink;
    if (Platform.isIOS) return TargetWebEngine.appleWebKit;
    return TargetWebEngine.chromiumBlink;
  }

  /// Active runtime engine in the current Flutter build.
  static TargetWebEngine get activeRuntimeEngine {
    if (kIsWeb) return TargetWebEngine.chromiumBlink;
    if (Platform.isMacOS || Platform.isIOS) {
      return cefDesktopEnabled && Platform.isMacOS
          ? TargetWebEngine.chromiumBlink
          : TargetWebEngine.appleWebKit;
    }
    if (Platform.isLinux) {
      return cefDesktopEnabled
          ? TargetWebEngine.chromiumBlink
          : TargetWebEngine.appleWebKit;
    }
    return TargetWebEngine.chromiumBlink;
  }

  /// Engine-matched desktop User-Agent so sites like YouTube never receive
  /// Chrome-only scripts inside WKWebView (macOS) or WebKitGTK (Linux).
  static String get desktopUserAgentForActiveEngine {
    if (!kIsWeb && Platform.isMacOS && !cefDesktopEnabled) {
      return macOsSafariUserAgent;
    }
    if (!kIsWeb && Platform.isLinux) {
      return linuxChromiumUserAgent;
    }
    return windowsChromiumUserAgent;
  }

  /// Engine-matched mobile User-Agent.
  static String get mobileUserAgentForActiveEngine {
    if (!kIsWeb && Platform.isIOS) return iosWebKitUserAgent;
    return androidChromiumUserAgent;
  }
}
