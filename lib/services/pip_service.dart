import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Flutter to Android native Picture-in-Picture (PiP) mode
/// so the browser / active video minimizes into a floating mini-window.
class PipService {
  static const MethodChannel _channel = MethodChannel('com.vidbrowser/pip');

  static Future<bool> enterNativePip() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>('enterPip');
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
