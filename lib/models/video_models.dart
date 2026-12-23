enum StreamType { direct, hls, dash }

class DetectedVideo {
  final String url;
  final String title;
  final String pageUrl;
  final StreamType streamType;
  final String mimeType;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final String? posterUrl;
  final String? contentLength;
  final Map<String, String> headers;
  final DateTime detectedAt;
  final bool isDrmProtected;

  DetectedVideo({
    required this.url,
    required this.title,
    required this.pageUrl,
    required this.streamType,
    this.mimeType = 'video/mp4',
    this.width,
    this.height,
    this.durationSeconds,
    this.posterUrl,
    this.contentLength,
    this.headers = const {},
    this.isDrmProtected = false,
    DateTime? detectedAt,
  }) : detectedAt = detectedAt ?? DateTime.now();

  String get resolutionLabel {
    if (width != null && height != null && height! > 0) {
      return '${width}x$height (${height}p)';
    }
    return 'Unknown resolution';
  }

  String get durationLabel {
    if (durationSeconds == null || durationSeconds! <= 0) return 'Unknown';
    final total = durationSeconds!.round();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:'
          '${m.toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get typeBadge {
    final base = switch (streamType) {
      StreamType.hls => 'HLS (.m3u8)',
      StreamType.dash => 'DASH (.mpd)',
      StreamType.direct => mimeType.split('/').last.toUpperCase(),
    };
    return isDrmProtected ? '$base • DRM' : base;
  }
}

class ResolutionPreset {
  final String id;
  final String label;
  final int height;
  final int defaultVideoBitrateKbps;
  final int audioBitrateKbps;
  final int defaultCrf;

  const ResolutionPreset({
    required this.id,
    required this.label,
    required this.height,
    required this.defaultVideoBitrateKbps,
    required this.audioBitrateKbps,
    required this.defaultCrf,
  });

  static const List<ResolutionPreset> all = [
    ResolutionPreset(
      id: '144p',
      label: '144p (Low)',
      height: 144,
      defaultVideoBitrateKbps: 150,
      audioBitrateKbps: 64,
      defaultCrf: 30,
    ),
    ResolutionPreset(
      id: '240p',
      label: '240p',
      height: 240,
      defaultVideoBitrateKbps: 350,
      audioBitrateKbps: 64,
      defaultCrf: 28,
    ),
    ResolutionPreset(
      id: '360p',
      label: '360p (SD)',
      height: 360,
      defaultVideoBitrateKbps: 700,
      audioBitrateKbps: 96,
      defaultCrf: 26,
    ),
    ResolutionPreset(
      id: '480p',
      label: '480p (SD+)',
      height: 480,
      defaultVideoBitrateKbps: 1200,
      audioBitrateKbps: 128,
      defaultCrf: 24,
    ),
    ResolutionPreset(
      id: '720p',
      label: '720p (HD)',
      height: 720,
      defaultVideoBitrateKbps: 2800,
      audioBitrateKbps: 128,
      defaultCrf: 23,
    ),
    ResolutionPreset(
      id: '1080p',
      label: '1080p (Full HD)',
      height: 1080,
      defaultVideoBitrateKbps: 5500,
      audioBitrateKbps: 192,
      defaultCrf: 22,
    ),
    ResolutionPreset(
      id: '1440p',
      label: '1440p (2K QHD)',
      height: 1440,
      defaultVideoBitrateKbps: 10000,
      audioBitrateKbps: 192,
      defaultCrf: 21,
    ),
    ResolutionPreset(
      id: '2160p',
      label: '2160p (4K UHD)',
      height: 2160,
      defaultVideoBitrateKbps: 20000,
      audioBitrateKbps: 256,
      defaultCrf: 20,
    ),
  ];
}

enum TaskStatus { queued, running, converting, completed, failed, cancelled }

class DownloadTaskItem {
  final String id;
  final DetectedVideo video;
  final String customName;
  final ResolutionPreset? targetResolution;
  String outputPath;
  TaskStatus status;
  double progress; // 0.0 to 1.0
  String statusMessage;
  int bytesDownloaded;
  int totalBytes;
  bool savedToGallery;

  DownloadTaskItem({
    required this.id,
    required this.video,
    required this.customName,
    this.targetResolution,
    required this.outputPath,
    this.status = TaskStatus.queued,
    this.progress = 0.0,
    this.statusMessage = 'Queued...',
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.savedToGallery = false,
  });

  String get displayLabel {
    final res = targetResolution?.id ?? 'Original';
    return '$customName ($res)';
  }

  String get formattedDownloadedMb =>
      (bytesDownloaded / (1024 * 1024)).toStringAsFixed(1);

  String get formattedTotalMb =>
      (totalBytes / (1024 * 1024)).toStringAsFixed(1);

  String get sizeSummary {
    if (status == TaskStatus.running) {
      if (totalBytes > 0) {
        return '$formattedDownloadedMb / $formattedTotalMb MB';
      }
      if (bytesDownloaded > 0) {
        return '$formattedDownloadedMb MB';
      }
      final hint = video.contentLength?.trim();
      return (hint != null && hint.isNotEmpty) ? hint : 'Calculating size...';
    }
    if (status == TaskStatus.converting) {
      if (bytesDownloaded > 0) {
        return 'Src $formattedDownloadedMb MB';
      }
      return 'Converting...';
    }
    if (bytesDownloaded > 0) {
      return '$formattedDownloadedMb MB';
    }
    if (totalBytes > 0) {
      return '$formattedTotalMb MB';
    }
    final hint = video.contentLength?.trim();
    return (hint != null && hint.isNotEmpty) ? hint : 'Size pending';
  }
}

class LocalMediaDetails {
  final String filePath;
  final String fileName;
  final int fileSizeBytes;
  final double durationSeconds;
  final int width;
  final int height;
  final String videoCodec;
  final String audioCodec;
  final int bitrateKbps;

  const LocalMediaDetails({
    required this.filePath,
    required this.fileName,
    required this.fileSizeBytes,
    required this.durationSeconds,
    required this.width,
    required this.height,
    required this.videoCodec,
    required this.audioCodec,
    required this.bitrateKbps,
  });

  String get sizeMb => (fileSizeBytes / (1024 * 1024)).toStringAsFixed(2);
}
