part of '../download_manager.dart';

extension _DownloadDirectStreamExt on DownloadManager {
  Future<void> _downloadDirectFile(
    DownloadTaskItem task, {
    required String finalOutputPath,
    required bool resumeFromExisting,
  }) async {
    final cancelToken = CancelToken();
    _registerToken(task.id, cancelToken);
    task.activeConnections = 1;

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
        _cancelTokens.remove(task.id);
        await _finalizeOrConvert(task, finalOutputPath);
        return;
      }

      final isPartial = statusCode == 206 && existingBytes > 0;
      final startOffset = isPartial ? existingBytes : 0;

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
          if (instSpeed >= 0) {
            task.speedBytesPerSec = task.speedBytesPerSec <= 0
                ? instSpeed
                : (task.speedBytesPerSec * 0.65 + instSpeed * 0.35);
          }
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
        _emitChange();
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
        _cancelTokens.remove(task.id);
        return;
      }

      _cancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;

      if (!await _validateDownloadedMedia(task, outFile, finalOutputPath)) {
        return;
      }
      await _finalizeOrConvert(task, finalOutputPath);
    } on DioException catch (e) {
      await sink?.flush().catchError((_) {});
      await sink?.close().catchError((_) {});
      _cancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      task.activeConnections = 0;

      if (_pausedTaskIds.contains(task.id)) {
        task.status = TaskStatus.paused;
        task.statusMessage = task.bytesDownloaded > 0
            ? 'Paused at ${task.formattedDownloadedMb} MB'
            : 'Paused';
      } else if (CancelToken.isCancel(e)) {
        task.status = TaskStatus.cancelled;
        task.statusMessage = 'Cancelled';
      } else {
        final code = e.response?.statusCode;
        task.status = TaskStatus.failed;
        task.statusMessage = (code == 403 || code == 410)
            ? 'Link expired (HTTP $code) — tap Update URL to resume'
            : 'Failed: ${e.message ?? e.type.name}';
      }
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
    } catch (e) {
      await sink?.flush().catchError((_) {});
      await sink?.close().catchError((_) {});
      _cancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      task.activeConnections = 0;
      if (_pausedTaskIds.contains(task.id)) {
        task.status = TaskStatus.paused;
        task.statusMessage = task.bytesDownloaded > 0
            ? 'Paused at ${task.formattedDownloadedMb} MB'
            : 'Paused';
      } else {
        task.status = TaskStatus.failed;
        task.statusMessage = 'Error: $e';
      }
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
    }
  }

  /// Validates the first 256 bytes so we never save an HTML error page or raw
  /// HLS text playlist as a corrupted `.mp4` file. Returns true if valid.
  Future<bool> _validateDownloadedMedia(
    DownloadTaskItem task,
    File outFile,
    String finalOutputPath,
  ) async {
    if (!await outFile.exists() || await outFile.length() == 0) {
      task.status = TaskStatus.failed;
      task.statusMessage =
          'Downloaded file was empty (link may require login or DRM)';
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
      return false;
    }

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
      task.statusMessage =
          'Detected HLS playlist, merging segments via FFmpeg...';
      _emitChange();
      await _downloadAdaptiveStream(task, finalOutputPath: finalOutputPath);
      return false;
    }

    if (headLower.startsWith('<!doctype') ||
        headLower.startsWith('<html') ||
        headLower.startsWith('<head') ||
        headLower.startsWith('<script') ||
        (headText.startsWith('{') && headText.contains('error'))) {
      await outFile.delete();
      task.status = TaskStatus.failed;
      task.statusMessage =
          'Server returned an HTML/login page instead of media data. Update URL or pick the stream link.';
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
      return false;
    }
    return true;
  }

}
