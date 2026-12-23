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

  DetectedVideo copyWith({
    String? url,
    String? title,
    int? width,
    int? height,
    double? durationSeconds,
    String? posterUrl,
    String? contentLength,
    Map<String, String>? headers,
  }) {
    return DetectedVideo(
      url: url ?? this.url,
      title: title ?? this.title,
      pageUrl: pageUrl,
      streamType: streamType,
      mimeType: mimeType,
      width: width ?? this.width,
      height: height ?? this.height,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      posterUrl: posterUrl ?? this.posterUrl,
      contentLength: contentLength ?? this.contentLength,
      headers: headers ?? this.headers,
      isDrmProtected: isDrmProtected,
      detectedAt: detectedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'pageUrl': pageUrl,
        'streamType': streamType.name,
        'mimeType': mimeType,
        'width': width,
        'height': height,
        'durationSeconds': durationSeconds,
        'posterUrl': posterUrl,
        'contentLength': contentLength,
        'headers': headers,
        'detectedAt': detectedAt.toIso8601String(),
        'isDrmProtected': isDrmProtected,
      };

  factory DetectedVideo.fromJson(Map<String, dynamic> json) {
    final typeName = json['streamType'] as String? ?? 'direct';
    final streamType = StreamType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => StreamType.direct,
    );
    final rawHeaders = json['headers'];
    final headers = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        headers[k.toString()] = v.toString();
      });
    }
    return DetectedVideo(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? 'Media',
      pageUrl: json['pageUrl'] as String? ?? '',
      streamType: streamType,
      mimeType: json['mimeType'] as String? ?? 'video/mp4',
      width: (json['width'] as num?)?.toInt(),
      height: (json['height'] as num?)?.toInt(),
      durationSeconds: (json['durationSeconds'] as num?)?.toDouble(),
      posterUrl: json['posterUrl'] as String?,
      contentLength: json['contentLength'] as String?,
      headers: headers,
      isDrmProtected: json['isDrmProtected'] as bool? ?? false,
      detectedAt: DateTime.tryParse(json['detectedAt'] as String? ?? ''),
    );
  }

  bool get isAudio {
    final m = mimeType.toLowerCase();
    final u = url.toLowerCase();
    if (m.startsWith('audio/')) return true;
    return RegExp(r'\.(mp3|m4a|aac|ogg|wav|flac)(\?.*|#.*)?$').hasMatch(u);
  }

  String get categoryFolder {
    if (isAudio) return 'Audio';
    if (mimeType.toLowerCase().startsWith('video/') ||
        streamType != StreamType.direct) {
      return 'Videos';
    }
    return 'Files';
  }

  String get fileExtensionHint {
    final u = url.toLowerCase();
    final m = mimeType.toLowerCase();
    for (final ext in [
      'mp3',
      'm4a',
      'aac',
      'ogg',
      'wav',
      'flac',
      'webm',
      'mkv',
      'mov',
      'm4v',
      'mp4',
    ]) {
      if (RegExp('\\.$ext(\\?.*|#.*)?\$').hasMatch(u)) return ext;
    }
    if (m.contains('mpeg') && m.startsWith('audio/')) return 'mp3';
    if (m.contains('mp4') && m.startsWith('audio/')) return 'm4a';
    if (m.contains('aac')) return 'aac';
    if (m.contains('ogg')) return 'ogg';
    if (m.contains('wav')) return 'wav';
    if (m.contains('flac')) return 'flac';
    if (m.contains('webm')) return 'webm';
    return isAudio ? 'mp3' : 'mp4';
  }

  String get resolutionLabel {
    if (isAudio) return 'Audio only';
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

  int? get contentLengthBytes {
    final raw = contentLength?.trim();
    if (raw == null || raw.isEmpty) return null;
    final pureInt = int.tryParse(raw.replaceAll(',', ''));
    if (pureInt != null && pureInt > 0) return pureInt;
    final match = RegExp(
      r'([0-9]+(?:\.[0-9]+)?)\s*(GB|MB|KB|B)',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) return null;
    final val = double.tryParse(match.group(1)!) ?? 0;
    final unit = match.group(2)!.toUpperCase();
    final mult = switch (unit) {
      'GB' => 1024 * 1024 * 1024,
      'MB' => 1024 * 1024,
      'KB' => 1024,
      _ => 1,
    };
    return (val * mult).round();
  }

  String get sourceSizeLabel {
    final bytes = contentLengthBytes;
    if (bytes != null && bytes > 0) return formatBytesCompact(bytes);
    final raw = contentLength?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return 'Adaptive / Unknown';
  }

  String get typeBadge {
    final base = switch (streamType) {
      StreamType.hls => 'HLS (.m3u8)',
      StreamType.dash => 'DASH (.mpd)',
      StreamType.direct => isAudio
          ? fileExtensionHint.toUpperCase()
          : mimeType.split('/').last.toUpperCase(),
    };
    return isDrmProtected ? '$base • DRM' : base;
  }
}

String formatBytesCompact(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String formatEtaSeconds(int seconds) {
  if (seconds <= 0) return '';
  if (seconds < 60) return '${seconds}s left';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  if (m < 60) return '${m}m ${s}s left';
  final h = m ~/ 60;
  final remM = m % 60;
  return '${h}h ${remM}m left';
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

  int get totalBitrateKbps => defaultVideoBitrateKbps + audioBitrateKbps;

  /// Estimates output file size in bytes for a given duration in seconds.
  int? estimateFileSizeBytes(double? durationSeconds) {
    if (durationSeconds == null || durationSeconds <= 0) return null;
    return ((totalBitrateKbps * 125.0) * durationSeconds * 1.03).round();
  }

  String estimateSizeLabel(double? durationSeconds) {
    final est = estimateFileSizeBytes(durationSeconds);
    if (est != null && est > 0) return '~${formatBytesCompact(est)}';
    final perMinMb = (totalBitrateKbps * 125.0 * 60.0) / (1024 * 1024);
    return '~${perMinMb.toStringAsFixed(1)} MB/min';
  }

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

  static ResolutionPreset? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }
}

enum TaskStatus {
  queued,
  running,
  paused,
  converting,
  completed,
  failed,
  cancelled,
}

class DownloadTaskItem {
  final String id;
  DetectedVideo video;
  final String customName;
  final ResolutionPreset? targetResolution;
  String outputPath;
  String finalOutputPath;
  TaskStatus status;
  double progress; // 0.0 to 1.0
  String statusMessage;
  int bytesDownloaded;
  int totalBytes;
  double speedBytesPerSec;
  int? etaSeconds;
  int activeConnections;
  bool savedToGallery;
  String? thumbnailPath;

  DownloadTaskItem({
    required this.id,
    required this.video,
    required this.customName,
    this.targetResolution,
    required this.outputPath,
    String? finalOutputPath,
    this.status = TaskStatus.queued,
    this.progress = 0.0,
    this.statusMessage = 'Queued...',
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0,
    this.etaSeconds,
    this.activeConnections = 1,
    this.savedToGallery = false,
    this.thumbnailPath,
  }) : finalOutputPath = finalOutputPath ?? outputPath;

  bool get isAudio => video.isAudio;

  String get categoryFolder => video.categoryFolder;

  bool get canResume =>
      status == TaskStatus.paused ||
      status == TaskStatus.failed ||
      status == TaskStatus.cancelled;

  String get displayLabel {
    final res = isAudio ? 'Audio' : (targetResolution?.id ?? 'Original');
    return '$customName ($res)';
  }

  String get formattedDownloadedMb =>
      (bytesDownloaded / (1024 * 1024)).toStringAsFixed(1);

  String get formattedTotalMb =>
      (totalBytes / (1024 * 1024)).toStringAsFixed(1);

  String get speedLabel {
    if (speedBytesPerSec <= 0) return '';
    return '${formatBytesCompact(speedBytesPerSec.round())}/s';
  }

  String get etaLabel =>
      (etaSeconds != null && etaSeconds! > 0)
          ? formatEtaSeconds(etaSeconds!)
          : '';

  String get sizeSummary {
    if (status == TaskStatus.running || status == TaskStatus.paused) {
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

  Map<String, dynamic> toJson() => {
        'id': id,
        'video': video.toJson(),
        'customName': customName,
        'targetResolutionId': targetResolution?.id,
        'outputPath': outputPath,
        'finalOutputPath': finalOutputPath,
        'status': status.name,
        'progress': progress,
        'statusMessage': statusMessage,
        'bytesDownloaded': bytesDownloaded,
        'totalBytes': totalBytes,
        'savedToGallery': savedToGallery,
        'thumbnailPath': thumbnailPath,
      };

  factory DownloadTaskItem.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status'] as String? ?? 'paused';
    var parsedStatus = TaskStatus.values.firstWhere(
      (e) => e.name == rawStatus,
      orElse: () => TaskStatus.paused,
    );
    // In-flight tasks restored after app restart come back safely paused.
    if (parsedStatus == TaskStatus.running ||
        parsedStatus == TaskStatus.converting ||
        parsedStatus == TaskStatus.queued) {
      parsedStatus = TaskStatus.paused;
    }
    final msg = parsedStatus == TaskStatus.paused &&
            (rawStatus == 'running' ||
                rawStatus == 'converting' ||
                rawStatus == 'queued')
        ? 'Paused (app restarted — tap Resume)'
        : (json['statusMessage'] as String? ?? '');
    return DownloadTaskItem(
      id: json['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      video: DetectedVideo.fromJson(
        Map<String, dynamic>.from(json['video'] as Map? ?? {}),
      ),
      customName: json['customName'] as String? ?? 'Media',
      targetResolution: ResolutionPreset.byId(
        json['targetResolutionId'] as String?,
      ),
      outputPath: json['outputPath'] as String? ?? '',
      finalOutputPath: json['finalOutputPath'] as String?,
      status: parsedStatus,
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      statusMessage: msg,
      bytesDownloaded: (json['bytesDownloaded'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      savedToGallery: json['savedToGallery'] as bool? ?? false,
      thumbnailPath: json['thumbnailPath'] as String?,
    );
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
