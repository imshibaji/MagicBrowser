import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/background_media_service.dart';
import 'package:magic_browser/services/pip_service.dart';

void main() {
  group('BackgroundMediaService', () {
    test('reports inactive by default and handles unsupported platforms safely', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(BackgroundMediaService.isRunning, isFalse);
      final started = await BackgroundMediaService.start(
        title: 'Test Audio',
        subtitle: 'example.com',
      );
      expect(started, isFalse);
      await BackgroundMediaService.update(
        title: 'Test Audio',
        isPlaying: false,
      );
      await BackgroundMediaService.stop();
      expect(BackgroundMediaService.isRunning, isFalse);
    });
  });

  group('PipService', () {
    test('returns false cleanly on non-Android test runners', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final entered = await PipService.enterNativePip(
        videoWidth: 1920,
        videoHeight: 1080,
      );
      expect(entered, isFalse);
    });
  });
}
