import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/models/video_models.dart';

void main() {
  group('DetectedVideo', () {
    test('serializes and deserializes JSON accurately', () {
      final original = DetectedVideo(
        url: 'https://example.com/sample.mp4',
        title: 'Sample Video',
        pageUrl: 'https://example.com/watch',
        streamType: StreamType.direct,
        mimeType: 'video/mp4',
        width: 1920,
        height: 1080,
        durationSeconds: 125,
        posterUrl: 'https://example.com/poster.jpg',
        contentLength: '5242880',
        headers: const {'Referer': 'https://example.com'},
        isDrmProtected: false,
      );

      final map = original.toJson();
      final restored = DetectedVideo.fromJson(map);

      expect(restored.url, original.url);
      expect(restored.title, original.title);
      expect(restored.pageUrl, original.pageUrl);
      expect(restored.streamType, StreamType.direct);
      expect(restored.width, 1920);
      expect(restored.height, 1080);
      expect(restored.durationSeconds, 125);
      expect(restored.posterUrl, original.posterUrl);
      expect(restored.isDrmProtected, isFalse);
      expect(restored.headers['Referer'], 'https://example.com');
    });

    test('computes labels, durations, sizes, and badges correctly', () {
      final hd = DetectedVideo(
        url: 'https://example.com/clip.mp4',
        title: 'HD Clip',
        pageUrl: 'https://example.com',
        streamType: StreamType.direct,
        width: 1280,
        height: 720,
        durationSeconds: 3661,
        contentLength: '10485760',
      );
      expect(hd.resolutionLabel, '1280x720 (720p)');
      expect(hd.durationLabel, '01:01:01');
      expect(hd.contentLengthBytes, 10485760);
      expect(hd.sourceSizeLabel, '10.0 MB');
      expect(hd.typeBadge, 'MP4');

      final audio = DetectedVideo(
        url: 'https://example.com/song.mp3',
        title: 'Song',
        pageUrl: 'https://example.com',
        streamType: StreamType.direct,
        mimeType: 'audio/mpeg',
      );
      expect(audio.isAudio, isTrue);
      expect(audio.resolutionLabel, 'Audio only');
      expect(audio.categoryFolder, 'Audio');

      final drm = DetectedVideo(
        url: 'https://example.com/stream.m3u8',
        title: 'Protected',
        pageUrl: 'https://example.com',
        streamType: StreamType.hls,
        isDrmProtected: true,
      );
      expect(drm.typeBadge, contains('DRM'));
    });

    test('copyWith updates url and headers without dropping fields', () {
      final base = DetectedVideo(
        url: 'https://example.com/old.mp4',
        title: 'Movie',
        pageUrl: 'https://example.com',
        streamType: StreamType.direct,
        width: 640,
        height: 360,
      );
      final updated = base.copyWith(
        url: 'https://example.com/new.mp4',
        headers: const {'Authorization': 'Bearer abc'},
      );
      expect(updated.url, 'https://example.com/new.mp4');
      expect(updated.headers['Authorization'], 'Bearer abc');
      expect(updated.title, 'Movie');
      expect(updated.width, 640);
    });
  });

  group('Formatting helpers & presets', () {
    test('formatBytesCompact formats B, KB, MB, GB', () {
      expect(formatBytesCompact(0), '0 B');
      expect(formatBytesCompact(512), '512 B');
      expect(formatBytesCompact(2048), '2.0 KB');
      expect(formatBytesCompact(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytesCompact(2 * 1024 * 1024 * 1024), '2.00 GB');
    });

    test('formatEtaSeconds formats seconds, minutes, hours', () {
      expect(formatEtaSeconds(0), '');
      expect(formatEtaSeconds(42), '42s left');
      expect(formatEtaSeconds(125), '2m 5s left');
      expect(formatEtaSeconds(3720), '1h 2m left');
    });

    test('ResolutionPreset.all includes 144p through 4K', () {
      final ids = ResolutionPreset.all.map((p) => p.id).toList();
      expect(ids, containsAll(['144p', '360p', '480p', '720p', '1080p', '2160p']));
    });
  });

  group('DownloadTaskItem & LocalMediaDetails', () {
    test('tracks status transitions, display labels, and media details', () {
      final video = DetectedVideo(
        url: 'https://example.com/v.mp4',
        title: 'Demo',
        pageUrl: 'https://example.com',
        streamType: StreamType.direct,
      );
      final task = DownloadTaskItem(
        id: 't1',
        video: video,
        customName: 'Demo',
        outputPath: '/tmp/demo.mp4',
        status: TaskStatus.paused,
        bytesDownloaded: 2 * 1024 * 1024,
      );
      expect(task.canResume, isTrue);
      expect(task.displayLabel, 'Demo (Original)');
      expect(task.formattedDownloadedMb, '2.0');

      task.status = TaskStatus.running;
      expect(task.canResume, isFalse);

      const media = LocalMediaDetails(
        filePath: '/tmp/demo.mp4',
        fileName: 'demo.mp4',
        fileSizeBytes: 2 * 1024 * 1024,
        durationSeconds: 30,
        width: 1280,
        height: 720,
        videoCodec: 'h264',
        audioCodec: 'aac',
        bitrateKbps: 2500,
      );
      expect(media.width, 1280);
      expect(media.videoCodec, 'h264');
      expect(media.sizeMb, '2.00');
    });
  });
}
