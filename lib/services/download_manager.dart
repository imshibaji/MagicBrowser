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
    if (cleaned.isEmpty) return 'video_${DateTime.now().millisecondsSinceEpoch}';
    return cleaned.length > 60 ? cleaned.substring(0, 60) : cleaned;
  }

  /// Downloads a video with the user's chosen filename and optional target
  /// resolution (`144p`–`2160p`). If [targetResolution] is provided, the video
  /// is automatically converted right after downloading and saved as
  /// `<customName>_<resolution>.mp4`.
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

    final ext = (targetResolution == null &&
            video.streamType == StreamType.direct &&
            video.mimeType.toLowerCase().contains('webm'))
        ? 'webm'
        : 'mp4';

    final fileTag = targetResolution?.id ?? 'original';
    final outputPath = '${dir.path}/${safeName}_$fileTag.$ext';
    final tempPath = targetResolution != null
        ? '${dir.path}/.tmp_${safeName}_$id.mp4'
        : outputPath;

    final task = DownloadTaskItem(
      id: id,
      video: video,
      customName: finalName,
      targetResolution: targetResolution,
      outputPath: tempPath,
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

    if (video.streamType == StreamType.hls ||
        video.streamType == StreamType.dash) {
      unawaited(_downloadAdaptiveStream(task, finalOutputPath: outputPath));
    } else {
      unawaited(_downloadDirectFile(task, finalOutputPath: outputPath));
    }
    return task;
  }

  Future<void> _downloadDirectFile(
    DownloadTaskItem task, {
    required String finalOutputPath,
  }) async {
    final cancelToken = CancelToken();
    _dioCancelTokens[task.id] = cancelToken;

    final reqHeaders = <String, String>{
      'Accept': '*/*',
      'Accept-Encoding': 'identity',
      ...task.video.headers,
    };

    Future<void> runDio(Map<String, String> headers) async {
      await _dio.download(
        task.video.url,
        task.outputPath,
        cancelToken: cancelToken,
        options: Options(
          headers: headers,
          followRedirects: true,
          maxRedirects: 8,
          validateStatus: (code) => code != null && code >= 200 && code < 400,
        ),
        onReceiveProgress: (received, total) {
          task.bytesDownloaded = received;
          task.totalBytes = total > 0 ? total : 0;
          if (total > 0) {
            task.progress = (received / total).clamp(0.0, 1.0);
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            final totalMb = (total / (1024 * 1024)).toStringAsFixed(1);
            task.statusMessage = 'Downloading $mb MB / $totalMb MB';
          } else {
            final mb = (received / (1024 * 1024)).toStringAsFixed(1);
            task.statusMessage = 'Downloaded $mb MB';
          }
          notifyListeners();
        },
      );
    }

    try {
      try {
        await runDio(reqHeaders);
      } on DioException catch (e) {
        // Retry once without Referer/Origin if CDN rejects hotlink headers with 403
        if (!CancelToken.isCancel(e) && e.response?.statusCode == 403) {
          final fallbackHeaders = <String, String>{
            'Accept': '*/*',
            if (reqHeaders['User-Agent'] != null)
              'User-Agent': reqHeaders['User-Agent']!,
          };
          await runDio(fallbackHeaders);
        } else {
          rethrow;
        }
      }

      final f = File(task.outputPath);
      if (!await f.exists() || await f.length() == 0) {
        task.status = TaskStatus.failed;
        task.statusMessage = 'Downloaded file was empty (link may require login or DRM)';
        _dioCancelTokens.remove(task.id);
        notifyListeners();
        return;
      }

      // Sniff first 256 bytes so we NEVER save a 0.1 MB HTML error page or
      // raw HLS (.m3u8) text playlist as a corrupted .mp4 file.
      final raf = await f.open();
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
        // Server sent an HLS playlist without .m3u8 in the URL -> remux via FFmpeg!
        await f.delete();
        _dioCancelTokens.remove(task.id);
        task.statusMessage = 'Detected HLS playlist, downloading segments via FFmpeg...';
        notifyListeners();
        await _downloadAdaptiveStream(task, finalOutputPath: finalOutputPath);
        return;
      }

      if (headLower.startsWith('<!doctype') ||
          headLower.startsWith('<html') ||
          headLower.startsWith('<head') ||
          headLower.startsWith('<script') ||
          (headText.startsWith('{') && headText.contains('error'))) {
        await f.delete();
        _dioCancelTokens.remove(task.id);
        task.status = TaskStatus.failed;
        task.statusMessage =
            'Server returned an HTML/login page instead of video data. Play the video briefly and pick the stream URL.';
        notifyListeners();
        return;
      }

      _dioCancelTokens.remove(task.id);
      await _finalizeOrConvert(task, finalOutputPath);
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        task.status = TaskStatus.cancelled;
        task.statusMessage = 'Cancelled';
      } else {
        task.status = TaskStatus.failed;
        task.statusMessage = 'Failed: ${e.message ?? e.type.name}';
      }
      _dioCancelTokens.remove(task.id);
      notifyListeners();
    } catch (e) {
      task.status = TaskStatus.failed;
      task.statusMessage = 'Error: $e';
      _dioCancelTokens.remove(task.id);
      notifyListeners();
    }
  }

  Future<void> _downloadAdaptiveStream(
    DownloadTaskItem task, {
    required String finalOutputPath,
  }) async {
    task.statusMessage = 'Downloading & remuxing stream...';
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
        final timeSec = statistics.getTime() / 1000.0;
        final total = task.video.durationSeconds;
        if (total != null && total > 0) {
          task.progress = (timeSec / total).clamp(0.0, 0.99);
          task.statusMessage =
              'Downloading ${(task.progress * 100).toStringAsFixed(0)}%';
        } else {
          task.statusMessage = 'Remuxed ${timeSec.toStringAsFixed(0)}s';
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
      final f = File(task.outputPath);
      if (await f.exists()) {
        task.bytesDownloaded = await f.length();
        task.totalBytes = task.bytesDownloaded;
      }
      task.statusMessage = 'Saved as original';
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

  /// Shares the downloaded video via the native Android share sheet (so the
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
        final mimeType = lower.endsWith('.webm')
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
