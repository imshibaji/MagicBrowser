import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Flutter's `DownloadManager` to Android's foreground `dataSync`
/// service so active downloads show live progress in the status bar and
/// keep running when minimized or with the screen off.
class BackgroundDownloadService {
  BackgroundDownloadService._();

  static const MethodChannel _channel =
      MethodChannel('com.shibaji.magic/download_bg');
  static bool _isRunning = false;
  static DateTime _lastUpdateAt = DateTime.fromMillisecondsSinceEpoch(0);

  static bool get isRunning => _isRunning;

  /// Updates (or starts) the foreground download notification.
  /// Throttled to ~400ms unless [force] is true to keep UI overhead negligible.
  static Future<void> update({
    required String title,
    required String subtitle,
    required int progressPercent,
    bool force = false,
  }) async {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    if (!force &&
        _isRunning &&
        now.difference(_lastUpdateAt).inMilliseconds < 650) {
      return;
    }
    _lastUpdateAt = now;
    _isRunning = true;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': title.trim().isEmpty ? 'Downloading media...' : title.trim(),
        'subtitle': subtitle.trim().isEmpty ? 'In progress' : subtitle.trim(),
        'progress': progressPercent,
      });
    } on PlatformException {
      // Ignore transient runner channel failures.
    } on MissingPluginException {
      _isRunning = false;
    }
  }

  /// Dismisses the foreground download notification and releases the wake lock.
  static Future<void> stop() async {
    if (!Platform.isAndroid || !_isRunning) return;
    _isRunning = false;
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // Already stopped.
    } on MissingPluginException {
      // Ignore on unsupported runners.
    }
  }
}
