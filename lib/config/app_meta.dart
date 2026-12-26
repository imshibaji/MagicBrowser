import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'browser_engine_config.dart';

class AppMeta {
  AppMeta._();

  static const String appName = 'Magic Browser';
  static const String packageName = 'com.shibaji.magic';
  static const String version = '1.0.76';
  static const int buildNumber = 77;
  static const String fullVersion = 'v$version+$buildNumber';
  static const String homeUrl = 'https://search.brave.com';

  /// Official GitHub repository for automatic updates & releases.
  static const String githubRepo = 'imshibaji/MagicBrowser';
  static const String githubUrl = 'https://github.com/imshibaji/MagicBrowser';

  static String get userAgentMobile =>
      BrowserEngineConfig.mobileUserAgentForActiveEngine;

  static String get userAgentDesktop =>
      BrowserEngineConfig.desktopUserAgentForActiveEngine;

  static bool get isDesktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  static bool get isMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool get isMacOS => !kIsWeb && Platform.isMacOS;

  static String get defaultUserAgent =>
      isDesktopPlatform ? userAgentDesktop : userAgentMobile;
}
