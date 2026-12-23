import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Flutter to the native Android foreground `mediaPlayback` service
/// so audio from any non-DRM website or local downloaded media continues
/// playing when minimized or with the screen off, with notification controls.
class BackgroundMediaService {
  BackgroundMediaService._();

  static const MethodChannel _channel = MethodChannel('com.shibaji.magic/media_bg');
  static bool _isRunning = false;

  static bool get isRunning => _isRunning;

  /// Registers a callback invoked when the user taps Play, Pause, or Stop
  /// on the Android media notification shade / lock screen.
  static void listenToRemoteActions(void Function(String action) onAction) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onMediaAction') {
        final action = call.arguments as String?;
        if (action != null && action.isNotEmpty) {
          onAction(action);
        }
      }
    });
  }

  /// Starts the foreground audio service with current media metadata.
  static Future<bool> start({
    required String title,
    String subtitle = 'Playing in background',
    bool isPlaying = true,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('start', {
        'title': title.trim().isEmpty ? 'Magic Browser' : title.trim(),
        'subtitle': subtitle.trim().isEmpty ? 'Playing in background' : subtitle.trim(),
        'isPlaying': isPlaying,
      });
      _isRunning = ok ?? false;
      return _isRunning;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Updates the notification title/subtitle/play state without restarting the service.
  static Future<void> update({
    required String title,
    String subtitle = 'Playing in background',
    required bool isPlaying,
  }) async {
    if (!Platform.isAndroid || !_isRunning) return;
    try {
      await _channel.invokeMethod<void>('update', {
        'title': title.trim().isEmpty ? 'Magic Browser' : title.trim(),
        'subtitle': subtitle.trim().isEmpty ? 'Playing in background' : subtitle.trim(),
        'isPlaying': isPlaying,
      });
    } on PlatformException {
      // Ignore transient platform channel errors during backgrounding.
    } on MissingPluginException {
      // Ignore on unsupported runners.
    }
  }

  /// Stops the foreground audio service and releases the wake lock.
  static Future<void> stop() async {
    if (!Platform.isAndroid) return;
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
