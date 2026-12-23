import 'dart:io';

import 'package:flutter/services.dart';

/// Bridges Flutter to Android native Picture-in-Picture (PiP) mode
/// with the active video player's exact aspect ratio and mode-change callback.
class PipService {
  static const MethodChannel _channel = MethodChannel('com.vidbrowser/pip');

  static void listenToPipChanges(void Function(bool isInPip) onChanged) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onPipModeChanged') {
        final inPip = call.arguments as bool? ?? false;
        onChanged(inPip);
      }
    });
  }

  static Future<bool> enterNativePip({
    int? videoWidth,
    int? videoHeight,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'enterPip',
        {
          'width': videoWidth ?? 16,
          'height': videoHeight ?? 9,
        },
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
