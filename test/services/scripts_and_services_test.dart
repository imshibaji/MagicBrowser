import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/background_media_js.dart';
import 'package:magic_browser/services/context_menu_js.dart';
import 'package:magic_browser/services/video_converter_service.dart';
import 'package:magic_browser/services/video_sniffer_js.dart';

void main() {
  group('BackgroundMediaJs', () {
    test('contains background play, PiP, reader mode, and night mode scripts', () {
      expect(BackgroundMediaJs.keepPlayingInBackgroundScript, contains('visibilitychange'));
      expect(BackgroundMediaJs.triggerVideoPipScript, contains('video'));
      expect(BackgroundMediaJs.toggleReaderModeScript, contains('style'));
      expect(BackgroundMediaJs.toggleNightModeScript, contains('style'));
    });
  });

  group('ContextMenuJs', () {
    test('uses hybrid link-only context menu while preserving native selection', () {
      expect(kContextMenuUserScript, contains('getSelection'));
      expect(kContextMenuUserScript, contains('onContextMenuRequested'));
      expect(kContextMenuUserScript, contains('resolveUrl'));
      expect(kContextMenuUserScript, contains('__vbGetLastTouchTarget'));
    });
  });

  group('VideoSnifferJs', () {
    test('sniffs non-DRM video and audio streams and poster images', () {
      expect(kVideoSnifferUserScript, contains('mp4'));
      expect(kVideoSnifferUserScript, contains('m3u8'));
      expect(kVideoSnifferUserScript, contains('mp3'));
      expect(kVideoSnifferUserScript, contains('og:image'));
      expect(kVideoSnifferUserScript, contains('twitter:image'));
      expect(kVideoSnifferUserScript, contains('MutationObserver'));
      expect(kVideoSnifferUserScript, contains('onDrmDetected'));
    });
  });

  group('ConversionResult', () {
    test('stores output status and file path cleanly', () {
      const ok = ConversionResult(
        success: true,
        outputPath: '/tmp/out.mp4',
      );
      expect(ok.success, isTrue);
      expect(ok.cancelled, isFalse);
      expect(ok.outputPath, '/tmp/out.mp4');
      expect(ok.errorMessage, isNull);
    });
  });
}
