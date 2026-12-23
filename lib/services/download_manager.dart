import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_models.dart';
import 'background_download_service.dart';
import 'video_converter_service.dart';

part 'download/download_direct.dart';
part 'download/download_direct_stream.dart';
part 'download/download_adaptive_merge.dart';

class DownloadManager extends ChangeNotifier {
  static const MethodChannel _platformChannel =
      MethodChannel('com.shibaji.magic/updater');
  static const int _chunkCount = 4;
  static const int _minChunkedSizeBytes = 2 * 1024 * 1024; // 2 MB

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 10),
      followRedirects: true,
    ),
  );

  final VideoConverterService _converter = VideoConverterService();
  final List<DownloadTaskItem> _tasks = [];
  final Map<String, List<CancelToken>> _cancelTokens = {};
  final Map<String, int> _ffmpegSessionIds = {};
  final Set<String> _pausedTaskIds = {};

  int _maxConcurrentDownloads = 3;
  bool _queueLoaded = false;
  Timer? _saveDebounce;

  DownloadManager() {
    unawaited(loadQueue());
  }

  List<DownloadTaskItem> get tasks => List.unmodifiable(_tasks);

  List<DownloadTaskItem> get completedTasks =>
      _tasks.where((t) => t.status == TaskStatus.completed).toList();

  int get maxConcurrentDownloads => _maxConcurrentDownloads;

  void setMaxConcurrentDownloads(int value) {
    final clamped = value.clamp(1, 4);
    if (_maxConcurrentDownloads == clamped) return;
    _maxConcurrentDownloads = clamped;
    notifyListeners();
    _scheduleQueueSave();
    _processQueue();
  }

  int get _activeCount => _tasks
      .where(
        (t) => t.status == TaskStatus.running || t.status == TaskStatus.converting,
      )
      .length;

  Future<Directory> getDownloadsDirectory({String? category}) async {
    final baseDir = await getApplicationDocumentsDirectory();
    final sub = (category != null && category.isNotEmpty)
        ? 'MagicBrowser/Downloads/$category'
        : 'MagicBrowser/Downloads';
    final dir = Directory('${baseDir.path}/$sub');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _getQueueFile() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${baseDir.path}/MagicBrowser');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/download_queue.json');
  }

  Future<void> loadQueue() async {
    if (_queueLoaded) return;
    _queueLoaded = true;
    try {
      final file = await _getQueueFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final maxC = decoded['maxConcurrentDownloads'];
        if (maxC is int) {
          _maxConcurrentDownloads = maxC.clamp(1, 4);
        }
        final list = decoded['tasks'];
        if (list is List) {
          _tasks.clear();
          for (final item in list) {
            if (item is Map) {
              _tasks.add(
                DownloadTaskItem.fromJson(Map<String, dynamic>.from(item)),
              );
            }
          }
          notifyListeners();
        }
      }
    } catch (_) {
      // Safe no-op in tests or when queue file is corrupt/unreadable.
    }
  }

  void _scheduleQueueSave() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), () {
      unawaited(_saveQueueNow());
    });
  }

  Future<void> _saveQueueNow() async {
    try {
      final file = await _getQueueFile();
      final payload = jsonEncode({
        'maxConcurrentDownloads': _maxConcurrentDownloads,
        'tasks': _tasks.map((t) => t.toJson()).toList(),
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {
      // Ignore write failures in read-only or test environments.
    }
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^a-zA-Z0-9 _-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    if (cleaned.isEmpty) return 'media_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }

  String _chunkPath(DownloadTaskItem task, int index) =>
      '${task.outputPath}.part$index';

  Future<void> _deleteChunks(DownloadTaskItem task) async {
    for (int i = 0; i < _chunkCount; i++) {
      final f = File(_chunkPath(task, i));
      if (await f.exists()) {
        await f.delete().catchError((_) {});
      }
    }
  }

  void _registerToken(String taskId, CancelToken token) {
    _cancelTokens.putIfAbsent(taskId, () => []).add(token);
  }

  void _cancelTokensFor(String taskId, String reason) {
    final tokens = _cancelTokens.remove(taskId);
    if (tokens == null) return;
    for (final t in tokens) {
      if (!t.isCancelled) t.cancel(reason);
    }
  }

  /// Enqueues a video or direct audio file into its category folder
  /// (`Downloads/Videos`, `Downloads/Audio`, or `Downloads/Files`).
  Future<DownloadTaskItem> enqueueDownload(
    DetectedVideo video, {
    String? customName,
    ResolutionPreset? targetResolution,
  }) async {
    final dir = await getDownloadsDirectory(category: video.categoryFolder);
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final finalName =
        (customName != null && customName.trim().isNotEmpty)
            ? customName.trim()
            : video.title;
    final safeName = _sanitizeFileName(finalName);

    final effectiveResolution = video.isAudio ? null : targetResolution;
    final ext = effectiveResolution != null
        ? 'mp4'
        : (video.streamType == StreamType.direct
            ? video.fileExtensionHint
            : 'mp4');

    final fileTag = video.isAudio
        ? 'audio'
        : (effectiveResolution?.id ?? 'original');
    final outputPath = '${dir.path}/${safeName}_$fileTag.$ext';
    final tempPath = effectiveResolution != null
        ? '${dir.path}/.tmp_${safeName}_$id.mp4'
        : outputPath;

    final task = DownloadTaskItem(
      id: id,
      video: video,
      customName: finalName,
      targetResolution: effectiveResolution,
      outputPath: tempPath,
      finalOutputPath: outputPath,
      status: TaskStatus.queued,
      statusMessage: 'Queued...',
    );

    _tasks.insert(0, task);

    if (video.isDrmProtected) {
      task.status = TaskStatus.failed;
      task.statusMessage =
          'Protected (DRM) stream — download unavailable. Use the provider\'s official offline option.';
      notifyListeners();
      _scheduleQueueSave();
      return task;
    }

    notifyListeners();
    _scheduleQueueSave();
    _processQueue();
    return task;
  }

  void _processQueue() {
    while (_activeCount < _maxConcurrentDownloads) {
      final idx = _tasks.lastIndexWhere((t) => t.status == TaskStatus.queued);
      if (idx == -1) break;
      final next = _tasks[idx];
      _startTask(next, resumeFromExisting: false);
    }
  }

  void _startTask(DownloadTaskItem task, {required bool resumeFromExisting}) {
    _pausedTaskIds.remove(task.id);
    task.status = TaskStatus.running;
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    if (!resumeFromExisting) {
      task.progress = 0.0;
      task.bytesDownloaded = 0;
      task.activeConnections = 1;
      task.statusMessage = 'Starting download...';
    } else {
      task.statusMessage = 'Resuming download...';
    }
    notifyListeners();
    _scheduleQueueSave();

    if (task.video.streamType == StreamType.hls ||
        task.video.streamType == StreamType.dash) {
      unawaited(
        _downloadAdaptiveStream(task, finalOutputPath: task.finalOutputPath),
      );
    } else {
      unawaited(
        _startDirectDownload(
          task,
          finalOutputPath: task.finalOutputPath,
          resumeFromExisting: resumeFromExisting,
        ),
      );
    }
  }

  Future<void> pauseTask(DownloadTaskItem task) async {
    if (task.status != TaskStatus.running &&
        task.status != TaskStatus.queued) {
      return;
    }
    _pausedTaskIds.add(task.id);
    task.status = TaskStatus.paused;
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    task.activeConnections = 0;
    _cancelTokensFor(task.id, 'Paused by user');
    final ffId = _ffmpegSessionIds[task.id];
    if (ffId != null) {
      await FFmpegKit.cancel(ffId);
    }
    task.statusMessage = task.bytesDownloaded > 0
        ? 'Paused at ${task.formattedDownloadedMb} MB'
        : 'Paused';
    notifyListeners();
    _scheduleQueueSave();
    _processQueue();
  }

  Future<void> resumeTask(DownloadTaskItem task) async {
    if (task.status == TaskStatus.running ||
        task.status == TaskStatus.converting ||
        task.status == TaskStatus.completed) {
      return;
    }
    if (task.video.isDrmProtected) {
      task.status = TaskStatus.failed;
      task.statusMessage =
          'Protected (DRM) stream — download unavailable. Use the provider\'s official offline option.';
      notifyListeners();
      _scheduleQueueSave();
      return;
    }
    if (_activeCount >= _maxConcurrentDownloads) {
      task.status = TaskStatus.queued;
      task.statusMessage = 'Queued (waiting for slot)...';
      notifyListeners();
      _scheduleQueueSave();
      return;
    }
    final isDirect = task.video.streamType == StreamType.direct;
    final hasFile = isDirect && await File(task.outputPath).exists();
    final hasChunk = isDirect && await File(_chunkPath(task, 0)).exists();
    _startTask(task, resumeFromExisting: hasFile || hasChunk);
  }

  Future<void> retryTask(DownloadTaskItem task) async {
    if (task.status == TaskStatus.running ||
        task.status == TaskStatus.converting) {
      return;
    }
    final f = File(task.outputPath);
    if (await f.exists() && await f.length() == 0) {
      await f.delete();
    }
    if (_activeCount >= _maxConcurrentDownloads) {
      task.status = TaskStatus.queued;
      task.statusMessage = 'Queued for retry...';
      notifyListeners();
      _scheduleQueueSave();
      return;
    }
    final isDirect = task.video.streamType == StreamType.direct;
    final canResume = isDirect &&
        (await f.exists() || await File(_chunkPath(task, 0)).exists());
    _startTask(task, resumeFromExisting: canResume);
  }

  /// Replaces an expired URL on a paused/failed/cancelled task and resumes
  /// downloading from existing partial bytes when supported by the server.
  Future<void> updateTaskUrl(DownloadTaskItem task, String newUrl) async {
    final trimmed = newUrl.trim();
    if (trimmed.isEmpty ||
        (!trimmed.startsWith('http://') && !trimmed.startsWith('https://'))) {
      return;
    }
    task.video = task.video.copyWith(url: trimmed);
    task.statusMessage = 'Link updated — resuming...';
    notifyListeners();
    _scheduleQueueSave();
    await resumeTask(task);
  }

  /// Updates any download task pointing to [oldPath] so it references the
  /// converted [newPath] after the original source file is deleted.
  void replaceSourceWithConverted({
    required String oldPath,
    required String newPath,
    int? newSizeBytes,
  }) {
    bool changed = false;
    for (final t in _tasks) {
      if (t.outputPath == oldPath || t.finalOutputPath == oldPath) {
        t.outputPath = newPath;
        t.finalOutputPath = newPath;
        if (newSizeBytes != null && newSizeBytes > 0) {
          t.bytesDownloaded = newSizeBytes;
          t.totalBytes = newSizeBytes;
        }
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      _scheduleQueueSave();
    }
  }

  Future<void> clearFinished() async {
    _tasks.removeWhere(
      (t) =>
          t.status == TaskStatus.completed || t.status == TaskStatus.cancelled,
    );
    notifyListeners();
    _scheduleQueueSave();
  }

  Future<void> cancelTask(DownloadTaskItem task) async {
    _pausedTaskIds.remove(task.id);
    _cancelTokensFor(task.id, 'Cancelled by user');
    final ffId = _ffmpegSessionIds[task.id];
    if (ffId != null) {
      await FFmpegKit.cancel(ffId);
    }
    if (task.status == TaskStatus.converting) {
      await _converter.cancelActiveConversion();
    }
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    task.activeConnections = 0;
    task.status = TaskStatus.cancelled;
    task.statusMessage = 'Cancelled';
    notifyListeners();
    _scheduleQueueSave();
    _processQueue();
  }

  Future<void> deleteTask(DownloadTaskItem task) async {
    await cancelTask(task);
    await _deleteChunks(task);
    final file = File(task.outputPath);
    if (await file.exists()) {
      await file.delete();
    }
    _tasks.removeWhere((t) => t.id == task.id);
    notifyListeners();
    _scheduleQueueSave();
  }

  Future<String?> saveToGallery(DownloadTaskItem task) async {
    if (task.isAudio) {
      return 'Audio saved locally at: ${task.outputPath}';
    }
    if (Platform.isLinux) {
      return 'Saved locally at: ${task.outputPath}';
    }
    try {
      final hasAccess = await Gal.hasPermission(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) return 'Gallery permission denied';
      }
      await Gal.putVideo(task.outputPath, album: 'Magic Browser');
      task.savedToGallery = true;
      notifyListeners();
      _scheduleQueueSave();
      return null;
    } catch (e) {
      return 'Could not save to gallery: $e';
    }
  }

  Future<String?> shareOrReveal(DownloadTaskItem task) async {
    final file = File(task.outputPath);
    if (!await file.exists()) {
      return 'File not found at: ${task.outputPath}';
    }
    try {
      if (Platform.isAndroid) {
        final lower = task.outputPath.toLowerCase();
        final mimeType = lower.endsWith('.mp3')
            ? 'audio/mpeg'
            : lower.endsWith('.m4a')
                ? 'audio/mp4'
                : lower.endsWith('.aac')
                    ? 'audio/aac'
                    : lower.endsWith('.ogg')
                        ? 'audio/ogg'
                        : lower.endsWith('.wav')
                            ? 'audio/wav'
                            : lower.endsWith('.flac')
                                ? 'audio/flac'
                                : lower.endsWith('.webm')
                                    ? 'video/webm'
                                    : lower.endsWith('.mkv')
                                        ? 'video/x-matroska'
                                        : lower.endsWith('.mov')
                                            ? 'video/quicktime'
                                            : 'video/mp4';
        await _platformChannel.invokeMethod<void>(
          'shareFile',
          {
            'path': task.outputPath,
            'mimeType': mimeType,
          },
        );
        return null;
      }
      if (Platform.isMacOS) {
        await Process.run('open', ['-R', task.outputPath]);
        return 'Revealed in Finder';
      }
      if (Platform.isWindows) {
        await Process.run('explorer', ['/select,', task.outputPath]);
        return 'Revealed in File Explorer';
      }
      if (Platform.isLinux) {
        await Process.run('xdg-open', [file.parent.path]);
        return 'Opened folder';
      }
      return 'Saved locally at: ${task.outputPath}';
    } catch (e) {
      return 'Could not share or reveal file: $e';
    }
  }

  void _syncBackgroundNotification() {
    final active = _tasks
        .where((t) =>
            t.status == TaskStatus.running ||
            t.status == TaskStatus.converting ||
            t.status == TaskStatus.queued)
        .toList();
    if (active.isEmpty) {
      unawaited(BackgroundDownloadService.stop());
      return;
    }
    final primary = active.firstWhere(
      (t) => t.status == TaskStatus.running || t.status == TaskStatus.converting,
      orElse: () => active.first,
    );
    final avgProgress = active.fold<double>(0, (s, t) => s + t.progress) / active.length;
    final pct = (avgProgress * 100).round().clamp(0, 100);
    final title = active.length == 1
        ? primary.customName
        : 'Downloading ${active.length} items ($pct%)';
    final speedMb = primary.speedBytesPerSec / (1024 * 1024);
    final speedStr = speedMb >= 0.05 ? '${speedMb.toStringAsFixed(1)} MB/s' : primary.statusMessage;
    final subtitle = active.length == 1 ? '$pct% • $speedStr' : '$pct% • $speedStr';
    unawaited(BackgroundDownloadService.update(
      title: title,
      subtitle: subtitle,
      progressPercent: primary.status == TaskStatus.converting ? -1 : pct,
    ));
  }

  /// Library-private notifier bridge for extension methods in part files.
  void _emitChange() {
    _syncBackgroundNotification();
    notifyListeners();
  }
}
