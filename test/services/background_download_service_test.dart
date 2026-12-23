import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/services/background_download_service.dart';

void main() {
  group('BackgroundDownloadService', () {
    test('safely no-ops on non-Android test runners', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      expect(BackgroundDownloadService.isRunning, isFalse);
      await BackgroundDownloadService.update(
        title: 'Sample Video',
        subtitle: '50% • 1.2 MB/s',
        progressPercent: 50,
        force: true,
      );
      await BackgroundDownloadService.stop();
      expect(BackgroundDownloadService.isRunning, isFalse);
    });
  });
}
