import 'dart:async';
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
import 'video_converter_service.dart';

class DownloadManager extends ChangeNotifier {
  static const MethodChannel _platformChannel =
      MethodChannel('com.shibaji.magic/updater');
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 10),
      followRedirects: true,
    ),
  );

  final VideoConverterService _converter = VideoConverterService();
  final List<DownloadTaskItem> _tasks = [];
  final Map<String, CancelToken> _dioCancelTokens = {};
  final Map<String, int> _ffmpegSessionIds = {};
  final Set<String> _pausedTaskIds = {};

  List<DownloadTaskItem> get tasks => List.unmodifiable(_tasks);

  List<DownloadTaskItem> get completedTasks =>
      _tasks.where((t) => t.status == TaskStatus.completed).toList();

  Future<Directory> getDownloadsDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${baseDir.path}/MagicBrowser/Downloads');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[^a-zA-Z0-9 _-]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    if (cleaned.isEmpty) return 'media_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }

  /// Downloads a video or direct audio file with the user's chosen filename
  /// and optional target resolution (`144p`–`2160p` for videos). If
  /// [targetResolution] is provided for a video, it is automatically converted
  /// right after downloading and saved as `<customName>_<resolution>.mp4`.
  Future<DownloadTaskItem> enqueueDownload(
    DetectedVideo video, {
    String? customName,
    ResolutionPreset? targetResolution,
  }) async {
    final dir = await getDownloadsDirectory();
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
      status: TaskStatus.running,
      statusMessage: 'Starting download...',
    );

    _tasks.insert(0, task);
    notifyListeners();

    if (video.isDrmProtected) {
      task.status = TaskStatus.failed;
      task.statusMessage =
          'Protected (DRM) stream — download unavailable. Use the provider\'s official offline option.';
      notifyListeners();
      return task;
    }

    _startTask(task, resumeFromExisting: false);
    return task;
  }

  void _startTask(DownloadTaskItem task, {required bool resumeFromExisting}) {
    _pausedTaskIds.remove(task.id);
    task.status = TaskStatus.running;
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    if (!resumeFromExisting) {
      task.progress = 0.0;
      task.bytesDownloaded = 0;
      task.statusMessage = 'Starting download...';
    } else {
      task.statusMessage = 'Resuming download...';
    }
    notifyListeners();

    if (task.video.streamType == StreamType.hls ||
        task.video.streamType == StreamType.dash) {
      unawaited(
        _downloadAdaptiveStream(task, finalOutputPath: task.finalOutputPath),
      );
    } else {
      unawaited(
        _downloadDirectFile(
          task,
          finalOutputPath: task.finalOutputPath,
          resumeFromExisting: resumeFromExisting,
        ),
      );
    }
  }

  Future<void> pauseTask(DownloadTaskItem task) async {
    if (task.status != TaskStatus.running) return;
    _pausedTaskIds.add(task.id);
    task.status = TaskStatus.paused;
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    final dioToken = _dioCancelTokens[task.id];
    if (dioToken != null && !dioToken.isCancelled) {
      dioToken.cancel('Paused by user');
    }
    final ffId = _ffmpegSessionIds[task.id];
    if (ffId != null) {
      await FFmpegKit.cancel(ffId);
    }
    task.statusMessage = task.bytesDownloaded > 0
        ? 'Paused at ${task.formattedDownloadedMb} MB'
        : 'Paused';
    notifyListeners();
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
      return;
    }
    final isDirect = task.video.streamType == StreamType.direct;
    final partExists = isDirect && await File(task.outputPath).exists();
    _startTask(task, resumeFromExisting: partExists);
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
    final canRangeResume =
        task.video.streamType == StreamType.direct && await f.exists();
    _startTask(task, resumeFromExisting: canRangeResume);
  }

  Future<void> _downloadDirectFile(
    DownloadTaskItem task, {
    required String finalOutputPath,
    required bool resumeFromExisting,
  }) async {
    final cancelToken = CancelToken();
    _dioCancelTokens[task.id] = cancelToken;

    final outFile = File(task.outputPath);
    int existingBytes = 0;
    if (resumeFromExisting && await outFile.exists()) {
      existingBytes = await outFile.length();
    }

    final reqHeaders = <String, String>{
      'Accept': '*/*',
      'Accept-Encoding': 'identity',
      ...task.video.headers,
      if (existingBytes > 0) 'Range': 'bytes=$existingBytes-',
    };

    Future<Response<ResponseBody>> requestStream(
      Map<String, String> headers,
    ) async {
      return _dio.get<ResponseBody>(
        task.video.url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          followRedirects: true,
          maxRedirects: 8,
          validateStatus: (code) =>
              code != null && ((code >= 200 && code < 400) || code == 416),
        ),
      );
    }

    IOSink? sink;
    try {
      Response<ResponseBody> response;
      try {
        response = await requestStream(reqHeaders);
      } on DioException catch (e) {
        // Retry once without Referer/Origin if CDN rejects hotlink headers with 403
        if (!CancelToken.isCancel(e) && e.response?.statusCode == 403) {
          final fallbackHeaders = <String, String>{
            'Accept': '*/*',
            if (reqHeaders['User-Agent'] != null)
              'User-Agent': reqHeaders['User-Agent']!,
            if (existingBytes > 0) 'Range': 'bytes=$existingBytes-',
          };
          response = await requestStream(fallbackHeaders);
        } else {
          rethrow;
        }
      }

      final statusCode = response.statusCode ?? 200;
      if (statusCode == 416 && existingBytes > 0) {
        // Already completely downloaded on disk
        _dioCancelTokens.remove(task.id);
        await _finalizeOrConvert(task, finalOutputPath);
        return;
      }

      final isPartial = statusCode == 206 && existingBytes > 0;
      int startOffset = isPartial ? existingBytes : 0;

      // Determine total file length from Content-Range or Content-Length
      int totalBytes = 0;
      final contentRange = response.headers.value('content-range');
      if (contentRange != null) {
        final match = RegExp(r'/(\d+)').firstMatch(contentRange);
        if (match != null) {
          totalBytes = int.tryParse(match.group(1)!) ?? 0;
        }
      }
      if (totalBytes <= 0) {
        final cl = int.tryParse(response.headers.value('content-length') ?? '');
        if (cl != null && cl > 0) {
          totalBytes = startOffset + cl;
        }
      }

      task.bytesDownloaded = startOffset;
      task.totalBytes = totalBytes;
      if (totalBytes > 0) {
        task.progress = (startOffset / totalBytes).clamp(0.0, 1.0);
      }

      sink = outFile.openWrite(
        mode: isPartial ? FileMode.append : FileMode.writeOnly,
      );

      final stream = response.data?.stream;
      if (stream == null) {
        throw StateError('Empty response stream');
      }

      final stopwatch = Stopwatch()..start();
      int lastReportedBytes = startOffset;
      int lastReportedMs = 0;
      int currentBytes = startOffset;

      final completer = Completer<void>();
      late final StreamSubscription<List<int>> sub;

      void updateProgress({bool force = false}) {
        final elapsedMs = stopwatch.elapsedMilliseconds;
        final deltaMs = elapsedMs - lastReportedMs;
        if (!force && deltaMs < 250) return;

        if (deltaMs > 0) {
          final instSpeed =
              ((currentBytes - lastReportedBytes) * 1000.0) / deltaMs;
          task.speedBytesPerSec = task.speedBytesPerSec <= 0
              ? instSpeed
              : (task.speedBytesPerSec * 0.65 + instSpeed * 0.35);
          lastReportedBytes = currentBytes;
          lastReportedMs = elapsedMs;
        }

        task.bytesDownloaded = currentBytes;
        if (task.totalBytes > 0) {
          task.progress = (currentBytes / task.totalBytes).clamp(0.0, 1.0);
          final remaining = task.totalBytes - currentBytes;
          task.etaSeconds =
              (task.speedBytesPerSec > 0 && remaining > 0)
                  ? (remaining / task.speedBytesPerSec).ceil()
                  : null;
          final parts = <String>[
            '${task.formattedDownloadedMb} / ${task.formattedTotalMb} MB',
            if (task.speedLabel.isNotEmpty) task.speedLabel,
            if (task.etaLabel.isNotEmpty) task.etaLabel,
          ];
          task.statusMessage = parts.join(' • ');
        } else {
          final parts = <String>[
            '${task.formattedDownloadedMb} MB',
            if (task.speedLabel.isNotEmpty) task.speedLabel,
          ];
          task.statusMessage = parts.join(' • ');
        }
        notifyListeners();
      }

      cancelToken.whenCancel.then((_) async {
        if (!completer.isCompleted) {
          await sub.cancel();
          completer.completeError(
            DioException.requestCancelled(
              requestOptions: response.requestOptions,
              reason: 'Cancelled/paused by user',
            ),
          );
        }
      });

      sub = stream.listen(
        (chunk) {
          if (cancelToken.isCancelled) return;
          sink?.add(chunk);
          currentBytes += chunk.length;
          updateProgress();
        },
        onError: (Object err, StackTrace st) {
          if (!completer.isCompleted) completer.completeError(err, st);
        },
        onDone: () {
          updateProgress(force: true);
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
      await sink.flush();
      await sink.close();
      sink = null;

      if (_pausedTaskIds.contains(task.id) || cancelToken.isCancelled) {
        _dioCancelTokens.remove(task.id);
        return;
      }

      if (!await outFile.exists() || await outFile.length() == 0) {
        task.status = TaskStatus.failed;
        task.statusMessage =
            'Downloaded file was empty (link may require login or DRM)';
        _dioCancelTokens.remove(task.id);
        notifyListeners();
        return;
      }

      // Sniff first 256 bytes so we NEVER save a 0.1 MB HTML error page or
      // raw HLS (.m3u8) text playlist as a corrupted .mp4 file.
      final raf = await outFile.open();
      String headText = '';
      try {
        final len = await raf.length();
        final sample = await raf.read(len < 256 ? len : 256);
        headText = String.fromCharCodes(sample).trimLeft();
      } finally {
        await raf.close();
      }
      final headLower = headText.toLowerCase();

      if (headText.startsWith('#EXTM3U')) {
        await outFile.delete();
        _dioCancelTokens.remove(task.id);
        task.statusMessage =
            'Detected HLS playlist, merging segments via FFmpeg...';
        notifyListeners();
        await _downloadAdaptiveStream(task, finalOutputPath: finalOutputPath);
        return;
      }

      if (headLower.startsWith('<!doctype') ||
          headLower.startsWith('<html') ||
          headLower.startsWith('<head') ||
          headLower.startsWith('<script') ||
          (headText.startsWith('{') && headText.contains('error'))) {
        await outFile.delete();
        _dioCancelTokens.remove(task.id);
        task.status = TaskStatus.failed;
        task.statusMessage =
            'Server returned an HTML/login page instead of media data. Play the video briefly and pick the stream URL.';
        notifyListeners();
        return;
      }

      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      _dioCancelTokens.remove(task.id);
      await _finalizeOrConvert(task, finalOutputPath);
    } on DioException catch (e) {
      await sink?.flush().catchError((_) {});
      await sink?.close().catchError((_) {});
      _dioCancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;

      if (_pausedTaskIds.contains(task.id)) {
        task.status = TaskStatus.paused;
        task.statusMessage = task.bytesDownloaded > 0
            ? 'Paused at ${task.formattedDownloadedMb} MB'
            : 'Paused';
      } else if (CancelToken.isCancel(e)) {
        task.status = TaskStatus.cancelled;
        task.statusMessage = 'Cancelled';
      } else {
        task.status = TaskStatus.failed;
        task.statusMessage = 'Failed: ${e.message ?? e.type.name}';
      }
      notifyListeners();
    } catch (e) {
      await sink?.flush().catchError((_) {});
      await sink?.close().catchError((_) {});
      _dioCancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      if (_pausedTaskIds.contains(task.id)) {
        task.status = TaskStatus.paused;
        task.statusMessage = task.bytesDownloaded > 0
            ? 'Paused at ${task.formattedDownloadedMb} MB'
            : 'Paused';
      } else {
        task.status = TaskStatus.failed;
        task.statusMessage = 'Error: $e';
      }
      notifyListeners();
    }
  }

  Future<void> _downloadAdaptiveStream(
    DownloadTaskItem task, {
    required String finalOutputPath,
  }) async {
    task.statusMessage = 'Downloading & merging stream...';
    notifyListeners();

    // Preflight: fail fast (instead of a corrupt/empty file) when the
    // manifest itself declares encryption. Detection only — no decryption.
    try {
      final manifestRes = await _dio.get<String>(
        task.video.url,
        options: Options(
          headers: task.video.headers,
          responseType: ResponseType.plain,
        ),
      );
      final manifest = (manifestRes.data ?? '').toLowerCase();
      final hlsEncrypted = manifest.contains('#ext-x-key') &&
          !manifest.contains('method=none');
      final dashProtected = manifest.contains('<contentprotection');
      if (manifest.isNotEmpty && (hlsEncrypted || dashProtected)) {
        task.status = TaskStatus.failed;
        task.statusMessage =
            'Protected (DRM/encrypted) stream — download unavailable. Use the provider\'s official offline option.';
        notifyListeners();
        return;
      }
    } catch (_) {
      // Manifest not readable (e.g. needs the WebView session) — let FFmpeg try.
    }

    final headerBuffer = StringBuffer();
    task.video.headers.forEach((k, v) {
      headerBuffer.write('$k: $v\r\n');
    });

    final headerArg = headerBuffer.isNotEmpty
        ? '-headers "${headerBuffer.toString()}" '
        : '';

    final cmd =
        '-reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 5 $headerArg'
        '-i "${task.video.url}" -c copy -bsf:a aac_adtstoasc -movflags +faststart '
        '-y "${task.outputPath}"';

    final session = await FFmpegKit.executeAsync(
      cmd,
      (Session completedSession) async {
        final rc = await completedSession.getReturnCode();
        _ffmpegSessionIds.remove(task.id);
        task.speedBytesPerSec = 0;
        task.etaSeconds = null;

        if (_pausedTaskIds.contains(task.id)) {
          task.status = TaskStatus.paused;
          task.statusMessage = 'Paused (stream restarts on resume)';
          notifyListeners();
          return;
        }

        if (ReturnCode.isSuccess(rc)) {
          final out = File(task.outputPath);
          if (!await out.exists() || await out.length() < 32 * 1024) {
            task.status = TaskStatus.failed;
            task.statusMessage =
                'Stream produced an empty/invalid file (may be DRM or expired link)';
            notifyListeners();
            return;
          }
          await _finalizeOrConvert(task, finalOutputPath);
        } else if (ReturnCode.isCancel(rc)) {
          task.status = TaskStatus.cancelled;
          task.statusMessage = 'Cancelled';
          notifyListeners();
        } else {
          task.status = TaskStatus.failed;
          task.statusMessage =
              'Stream failed (may be DRM-encrypted or expired link)';
          notifyListeners();
        }
      },
      null,
      (statistics) {
        if (_pausedTaskIds.contains(task.id)) return;
        final timeSec = statistics.getTime() / 1000.0;
        final total = task.video.durationSeconds;
        final sz = statistics.getSize();
        if (sz > 0) task.bytesDownloaded = sz;
        if (total != null && total > 0) {
          task.progress = (timeSec / total).clamp(0.0, 0.99);
          task.statusMessage =
              'Merging ${(task.progress * 100).toStringAsFixed(0)}%';
        } else {
          task.statusMessage = 'Merged ${timeSec.toStringAsFixed(0)}s';
        }
        notifyListeners();
      },
    );

    final sessionId = session.getSessionId();
    if (sessionId != null) {
      _ffmpegSessionIds[task.id] = sessionId;
    }
    FFmpegKitConfig.enableLogCallback(null);
  }

  Future<void> _finalizeOrConvert(
    DownloadTaskItem task,
    String finalOutputPath,
  ) async {
    final target = task.targetResolution;
    if (target == null) {
      task.status = TaskStatus.completed;
      task.progress = 1.0;
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      final f = File(task.outputPath);
      if (await f.exists()) {
        task.bytesDownloaded = await f.length();
        task.totalBytes = task.bytesDownloaded;
      }
      task.statusMessage = task.isAudio ? 'Saved audio' : 'Saved as original';
      notifyListeners();
      return;
    }

    // Auto-convert downloaded file to the user's selected resolution
    task.status = TaskStatus.converting;
    task.progress = 0.0;
    task.statusMessage = 'Converting to ${target.id}...';
    notifyListeners();

    final info = await _converter.inspectVideo(task.outputPath);
    final duration = info?.durationSeconds ?? task.video.durationSeconds ?? 0;

    final result = await _converter.convertResolution(
      inputPath: task.outputPath,
      preset: target,
      totalDurationSeconds: duration,
      explicitOutputPath: finalOutputPath,
      onProgress: (p, detail) {
        task.progress = p;
        task.statusMessage = 'Converting to ${target.id}: $detail';
        notifyListeners();
      },
    );

    // Delete temporary source file after conversion attempt
    final tmp = File(task.outputPath);
    if (task.outputPath != finalOutputPath && await tmp.exists()) {
      await tmp.delete();
    }

    if (result.success && result.outputPath != null) {
      task.outputPath = result.outputPath!;
      task.status = TaskStatus.completed;
      task.progress = 1.0;
      final outFile = File(task.outputPath);
      if (await outFile.exists()) {
        task.bytesDownloaded = await outFile.length();
        task.totalBytes = task.bytesDownloaded;
      }
      task.statusMessage = 'Ready (${target.id} MP4)';
    } else if (result.cancelled) {
      task.status = TaskStatus.cancelled;
      task.statusMessage = 'Cancelled';
    } else {
      task.status = TaskStatus.failed;
      task.statusMessage = 'Convert failed: ${result.errorMessage}';
    }
    notifyListeners();
  }

  Future<void> cancelTask(DownloadTaskItem task) async {
    _pausedTaskIds.remove(task.id);
    final dioToken = _dioCancelTokens[task.id];
    if (dioToken != null && !dioToken.isCancelled) {
      dioToken.cancel('Cancelled by user');
    }
    final ffId = _ffmpegSessionIds[task.id];
    if (ffId != null) {
      await FFmpegKit.cancel(ffId);
    }
    if (task.status == TaskStatus.converting) {
      await _converter.cancelActiveConversion();
    }
    task.speedBytesPerSec = 0;
    task.etaSeconds = null;
    task.status = TaskStatus.cancelled;
    task.statusMessage = 'Cancelled';
    notifyListeners();
  }

  Future<void> deleteTask(DownloadTaskItem task) async {
    await cancelTask(task);
    final file = File(task.outputPath);
    if (await file.exists()) {
      await file.delete();
    }
    _tasks.removeWhere((t) => t.id == task.id);
    notifyListeners();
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
      return null;
    } catch (e) {
      return 'Could not save to gallery: $e';
    }
  }

  /// Shares the downloaded media via the native Android share sheet (so the
  /// user can copy/send it to any app, Drive, or folder) or reveals it inside
  /// the OS file manager on macOS, Windows, and Linux.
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
}
