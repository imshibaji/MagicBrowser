import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/background_media_service.dart';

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

}
