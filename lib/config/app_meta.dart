import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

class AppMeta {
  AppMeta._();

  static const String appName = 'Magic Browser';
  static const String packageName = 'com.shibaji.magic';
  static const String version = '1.0.27';
  static const int buildNumber = 28;
  static const String fullVersion = 'v$version+$buildNumber';
  static const String homeUrl = 'https://search.brave.com';

  /// Official GitHub repository for automatic updates & releases.
  static const String githubRepo = 'imshibaji/MagicBrowser';
  static const String githubUrl = 'https://github.com/imshibaji/MagicBrowser';

  static const String userAgentMobile =
      'Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const String userAgentDesktop =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  static bool get isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool get isMacOS => !kIsWeb && Platform.isMacOS;

  static String get defaultUserAgent =>
      isDesktopPlatform ? userAgentDesktop : userAgentMobile;
}
