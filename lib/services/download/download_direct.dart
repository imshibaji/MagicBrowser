part of '../download_manager.dart';

extension _DownloadDirectChunkedExt on DownloadManager {
  Future<({int totalBytes, bool supportsRange})> _probeDirectServer(
    DownloadTaskItem task,
  ) async {
    final headers = <String, String>{
      'Accept': '*/*',
      'Accept-Encoding': 'identity',
      ...task.video.headers,
    };
    try {
      final head = await _dio.head<void>(
        task.video.url,
        options: Options(
          headers: headers,
          followRedirects: true,
          maxRedirects: 8,
          validateStatus: (code) => code != null && code >= 200 && code < 400,
        ),
      );
      final cl = int.tryParse(head.headers.value('content-length') ?? '') ?? 0;
      final ar = (head.headers.value('accept-ranges') ?? '').toLowerCase();
      final supportsRange = ar.contains('bytes');
      return (totalBytes: cl, supportsRange: supportsRange);
    } catch (_) {
      return (totalBytes: 0, supportsRange: false);
    }
  }

  Future<void> _startDirectDownload(
    DownloadTaskItem task, {
    required String finalOutputPath,
    required bool resumeFromExisting,
  }) async {
    final hasExistingChunks =
        resumeFromExisting && await File(_chunkPath(task, 0)).exists();
    final hasExistingSingle =
        resumeFromExisting && await File(task.outputPath).exists();

    if (hasExistingChunks && task.totalBytes >= DownloadManager._minChunkedSizeBytes) {
      await _downloadDirectChunked(
        task,
        totalBytes: task.totalBytes,
        finalOutputPath: finalOutputPath,
      );
      return;
    }

    if (!hasExistingSingle) {
      final probe = await _probeDirectServer(task);
      if (probe.supportsRange && probe.totalBytes >= DownloadManager._minChunkedSizeBytes) {
        task.totalBytes = probe.totalBytes;
        await _downloadDirectChunked(
          task,
          totalBytes: probe.totalBytes,
          finalOutputPath: finalOutputPath,
        );
        return;
      }
    }

    await _downloadDirectFile(
      task,
      finalOutputPath: finalOutputPath,
      resumeFromExisting: resumeFromExisting,
    );
  }

  Future<void> _downloadDirectChunked(
    DownloadTaskItem task, {
    required int totalBytes,
    required String finalOutputPath,
  }) async {
    final chunkSize = (totalBytes / DownloadManager._chunkCount).ceil();
    final chunkBytes = List<int>.filled(DownloadManager._chunkCount, 0);
    task.activeConnections = DownloadManager._chunkCount;
    task.totalBytes = totalBytes;

    final stopwatch = Stopwatch()..start();
    int lastReportedTotal = 0;
    int lastReportedMs = 0;

    void reportCombinedProgress({bool force = false}) {
      final elapsedMs = stopwatch.elapsedMilliseconds;
      final deltaMs = elapsedMs - lastReportedMs;
      if (!force && deltaMs < 250) return;

      final combined = chunkBytes.fold<int>(0, (a, b) => a + b);
      if (deltaMs > 0) {
        final instSpeed = ((combined - lastReportedTotal) * 1000.0) / deltaMs;
        if (instSpeed >= 0) {
          task.speedBytesPerSec = task.speedBytesPerSec <= 0
              ? instSpeed
              : (task.speedBytesPerSec * 0.65 + instSpeed * 0.35);
        }
        lastReportedTotal = combined;
        lastReportedMs = elapsedMs;
      }
      task.bytesDownloaded = combined;
      task.progress = (combined / totalBytes).clamp(0.0, 1.0);
      final remaining = totalBytes - combined;
      task.etaSeconds = (task.speedBytesPerSec > 0 && remaining > 0)
          ? (remaining / task.speedBytesPerSec).ceil()
          : null;
      final parts = <String>[
        '${DownloadManager._chunkCount}×',
        '${task.formattedDownloadedMb} / ${task.formattedTotalMb} MB',
        if (task.speedLabel.isNotEmpty) task.speedLabel,
        if (task.etaLabel.isNotEmpty) task.etaLabel,
      ];
      task.statusMessage = parts.join(' • ');
      _emitChange();
    }

    try {
      final futures = <Future<void>>[];
      for (int i = 0; i < DownloadManager._chunkCount; i++) {
        final start = i * chunkSize;
        final end = ((i + 1) * chunkSize - 1).clamp(0, totalBytes - 1);
        final expectedLen = end - start + 1;
        final partFile = File(_chunkPath(task, i));
        int already = 0;
        if (await partFile.exists()) {
          already = await partFile.length();
          if (already > expectedLen) {
            await partFile.delete();
            already = 0;
          }
        }
        chunkBytes[i] = already;
        if (already >= expectedLen) {
          continue;
        }
        lastReportedTotal += already;

        futures.add(
          _downloadSingleRangeChunk(
            task: task,
            index: i,
            partFile: partFile,
            rangeStart: start + already,
            rangeEnd: end,
            initialOffset: already,
            onBytes: (totalForChunk) {
              chunkBytes[i] = totalForChunk;
              reportCombinedProgress();
            },
          ),
        );
      }

      await Future.wait(futures);
      reportCombinedProgress(force: true);

      if (_pausedTaskIds.contains(task.id) ||
          task.status == TaskStatus.cancelled) {
        return;
      }

      // Merge all part files sequentially into task.outputPath
      task.statusMessage = 'Merging ${DownloadManager._chunkCount} sections...';
      _emitChange();

      final outFile = File(task.outputPath);
      final outSink = outFile.openWrite(mode: FileMode.writeOnly);
      try {
        for (int i = 0; i < DownloadManager._chunkCount; i++) {
          final partFile = File(_chunkPath(task, i));
          if (!await partFile.exists()) {
            throw StateError('Missing chunk $i');
          }
          await outSink.addStream(partFile.openRead());
        }
      } finally {
        await outSink.flush();
        await outSink.close();
      }
      await _deleteChunks(task);
      _cancelTokens.remove(task.id);
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      task.activeConnections = 1;

      if (!await _validateDownloadedMedia(task, outFile, finalOutputPath)) {
        return;
      }
      await _finalizeOrConvert(task, finalOutputPath);
    } on DioException catch (e) {
      _cancelTokensFor(task.id, 'Chunk failed/cancelled');
      task.speedBytesPerSec = 0;
      task.etaSeconds = null;
      task.activeConnections = 0;
      if (_pausedTaskIds.contains(task.id)) {
        task.status = TaskStatus.paused;
        task.statusMessage = task.bytesDownloaded > 0
            ? 'Paused at ${task.formattedDownloadedMb} MB'
            : 'Paused';
        _emitChange();
        _scheduleQueueSave();
        _processQueue();
      } else if (CancelToken.isCancel(e)) {
        task.status = TaskStatus.cancelled;
        task.statusMessage = 'Cancelled';
        _emitChange();
        _scheduleQueueSave();
        _processQueue();
      } else {
        // Automatic single-connection fallback (handles servers rejecting Range/206 or 4 parallel sockets)
        await _deleteChunks(task);
        task.statusMessage = 'Switching to direct stream...';
        _emitChange();
        await _downloadDirectFile(
          task,
          finalOutputPath: finalOutputPath,
          resumeFromExisting: false,
        );
      }
    } catch (e) {
      _cancelTokensFor(task.id, 'Chunk error');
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

  Future<void> _downloadSingleRangeChunk({
    required DownloadTaskItem task,
    required int index,
    required File partFile,
    required int rangeStart,
    required int rangeEnd,
    required int initialOffset,
    required void Function(int bytesForChunk) onBytes,
  }) async {
    final token = CancelToken();
    _registerToken(task.id, token);

    final headers = <String, String>{
      'Accept': '*/*',
      'Accept-Encoding': 'identity',
      ...task.video.headers,
      'Range': 'bytes=$rangeStart-$rangeEnd',
    };

    final response = await _dio.get<ResponseBody>(
      task.video.url,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        headers: headers,
        followRedirects: true,
        maxRedirects: 8,
        validateStatus: (code) => code != null && code == 206,
      ),
    );

    final stream = response.data?.stream;
    if (stream == null) {
      throw StateError('Empty chunk stream for part $index');
    }

    final sink = partFile.openWrite(
      mode: initialOffset > 0 ? FileMode.append : FileMode.writeOnly,
    );
    int chunkWritten = initialOffset;
    final completer = Completer<void>();
    late final StreamSubscription<List<int>> sub;

    token.whenCancel.then((_) async {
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
        if (token.isCancelled) return;
        sink.add(chunk);
        chunkWritten += chunk.length;
        onBytes(chunkWritten);
      },
      onError: (Object err, StackTrace st) {
        if (!completer.isCompleted) completer.completeError(err, st);
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    try {
      await completer.future;
    } finally {
      await sink.flush().catchError((_) {});
      await sink.close().catchError((_) {});
    }
  }

}
