part of '../download_manager.dart';

extension DownloadAdaptiveMergeExt on DownloadManager {
  /// Downloads multiple non-DRM clips in order and merges them via FFmpeg into
  /// a single playable `.mp4` file (fast `-c copy` concat first, with automatic
  /// re-encode fallback when clips have mismatched codecs/resolutions).
  Future<DownloadTaskItem> mergeMultipleVideos({
    required List<DetectedVideo> clips,
    required String customName,
    ResolutionPreset? targetResolution,
  }) async {
    final nonDrm = clips.where((c) => !c.isDrmProtected).toList();
    final dir = await this.getDownloadsDirectory(category: 'Videos');
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final finalName = customName.trim().isNotEmpty ? customName.trim() : 'Merged_Video';
    final safeName = _sanitizeFileName(finalName);
    final fileTag = targetResolution?.id ?? 'merged';
    final finalOutputPath = '${dir.path}/${safeName}_$fileTag.mp4';
    final mergedTempPath = targetResolution != null
        ? '${dir.path}/.tmp_merge_${safeName}_$id.mp4'
        : finalOutputPath;

    final primaryBase = nonDrm.isNotEmpty ? nonDrm.first : clips.first;
    final sumDurationSec = nonDrm.fold<double>(
      0,
      (sum, c) => sum + ((c.durationSeconds ?? 0) > 0 ? c.durationSeconds! : 0),
    );
    final firstPoster = nonDrm
        .map((c) => c.posterUrl?.trim() ?? '')
        .firstWhere((p) => p.isNotEmpty, orElse: () => '');
    final primary = primaryBase.copyWith(
      durationSeconds: sumDurationSec > 0 ? sumDurationSec : primaryBase.durationSeconds,
      posterUrl: firstPoster.isNotEmpty ? firstPoster : primaryBase.posterUrl,
    );
    final task = DownloadTaskItem(
      id: id,
      video: primary,
      customName: '$finalName (${nonDrm.length} clips)',
      targetResolution: targetResolution,
      outputPath: mergedTempPath,
      finalOutputPath: finalOutputPath,
      status: TaskStatus.running,
      statusMessage: 'Preparing ${nonDrm.length} clips...',
    );

    _tasks.insert(0, task);
    if (nonDrm.length < 2) {
      task.status = TaskStatus.failed;
      task.statusMessage = 'Need at least 2 non-DRM clips to merge.';
      _emitChange();
      _scheduleQueueSave();
      return task;
    }

    _emitChange();
    _scheduleQueueSave();
    unawaited(_runMultiClipMerge(task, nonDrm, finalOutputPath));
    return task;
  }

  Future<void> _runMultiClipMerge(
    DownloadTaskItem task,
    List<DetectedVideo> clips,
    String finalOutputPath,
  ) async {
    final tempDir = await this.getDownloadsDirectory(category: 'Videos');
    final workDir = Directory('${tempDir.path}/.merge_${task.id}');
    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }

    final downloadedPaths = <String>[];
    final cancelToken = CancelToken();
    _registerToken(task.id, cancelToken);

    try {
      for (int i = 0; i < clips.length; i++) {
        if (_pausedTaskIds.contains(task.id) || cancelToken.isCancelled) {
          task.status = _pausedTaskIds.contains(task.id)
              ? TaskStatus.paused
              : TaskStatus.cancelled;
          task.statusMessage = 'Stopped at clip ${i + 1}/${clips.length}';
          _emitChange();
          _scheduleQueueSave();
          return;
        }
        final clip = clips[i];
        final clipPath = '${workDir.path}/clip_${i.toString().padLeft(3, '0')}.mp4';
        task.progress = (i / clips.length) * 0.75;
        task.statusMessage = 'Downloading clip ${i + 1}/${clips.length}...';
        _emitChange();

        if (clip.streamType == StreamType.hls || clip.streamType == StreamType.dash) {
          final headerBuffer = StringBuffer();
          clip.headers.forEach((k, v) => headerBuffer.write('$k: $v\r\n'));
          final headerArg = headerBuffer.isNotEmpty
              ? '-headers "${headerBuffer.toString()}" '
              : '';
          final ffCmd =
              '-reconnect 1 -reconnect_streamed 1 -reconnect_delay_max 5 $headerArg'
              '-i "${clip.url}" -c copy -bsf:a aac_adtstoasc -y "$clipPath"';
          final session = await FFmpegKit.execute(ffCmd);
          final rc = await session.getReturnCode();
          if (!ReturnCode.isSuccess(rc)) {
            throw StateError('Clip ${i + 1} failed to download/remux');
          }
        } else {
          await _dio.download(
            clip.url,
            clipPath,
            cancelToken: cancelToken,
            options: Options(
              headers: {
                'Accept': '*/*',
                'Accept-Encoding': 'identity',
                ...clip.headers,
              },
              followRedirects: true,
              maxRedirects: 8,
            ),
            onReceiveProgress: (received, total) {
              if (total > 0) {
                final clipFrac = (received / total).clamp(0.0, 1.0);
                task.progress = ((i + clipFrac) / clips.length) * 0.75;
                task.bytesDownloaded = received;
                task.statusMessage =
                    'Clip ${i + 1}/${clips.length} • ${(clipFrac * 100).toStringAsFixed(0)}%';
                _emitChange();
              }
            },
          );
        }

        final f = File(clipPath);
        if (!await f.exists() || await f.length() < 1024) {
          throw StateError('Clip ${i + 1} was empty or invalid');
        }
        downloadedPaths.add(clipPath);
      }

      // Build FFmpeg concat list
      task.progress = 0.80;
      task.statusMessage = 'Merging ${downloadedPaths.length} clips into 1 video...';
      _emitChange();

      final listFile = File('${workDir.path}/concat_list.txt');
      final listContent = downloadedPaths
          .map((p) => "file '${p.replaceAll("'", "'\''")}'")
          .join('\n');
      await listFile.writeAsString(listContent, flush: true);

      // Fast lossless concat copy first
      final copyCmd =
          '-f concat -safe 0 -i "${listFile.path}" -c copy -movflags +faststart '
          '-y "${task.outputPath}"';
      var mergeSession = await FFmpegKit.execute(copyCmd);
      var rc = await mergeSession.getReturnCode();

      // Fallback to re-encode if clips have different codecs/resolutions
      if (!ReturnCode.isSuccess(rc)) {
        task.progress = 0.85;
        task.statusMessage = 'Re-encoding & merging clips...';
        _emitChange();
        final reencodeCmd =
            '-f concat -safe 0 -i "${listFile.path}" -c:v libx264 -preset veryfast '
            '-crf 23 -c:a aac -movflags +faststart -y "${task.outputPath}"';
        mergeSession = await FFmpegKit.execute(reencodeCmd);
        rc = await mergeSession.getReturnCode();
      }

      if (!ReturnCode.isSuccess(rc)) {
        throw StateError('FFmpeg could not merge these clips');
      }

      _cancelTokens.remove(task.id);
      // Read exact total merged duration & dimensions from the merged file
      try {
        final mergedInfo = await _converter.inspectVideo(task.outputPath);
        if (mergedInfo != null) {
          task.video = task.video.copyWith(
            durationSeconds: mergedInfo.durationSeconds > 0
                ? mergedInfo.durationSeconds
                : task.video.durationSeconds,
            width: mergedInfo.width > 0 ? mergedInfo.width : task.video.width,
            height: mergedInfo.height > 0 ? mergedInfo.height : task.video.height,
          );
        }
      } catch (_) {}
      await _finalizeOrConvert(task, finalOutputPath);
    } catch (e) {
      _cancelTokens.remove(task.id);
      task.status = TaskStatus.failed;
      task.statusMessage = 'Merge failed: $e';
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
    } finally {
      if (await workDir.exists()) {
        await workDir.delete(recursive: true).catchError((_) {});
      }
    }
  }


  Future<void> _downloadAdaptiveStream(
    DownloadTaskItem task, {
    required String finalOutputPath,
  }) async {
    task.activeConnections = 1;
    task.statusMessage = 'Downloading & merging stream...';
    _emitChange();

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
        _emitChange();
        _scheduleQueueSave();
        _processQueue();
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
        task.activeConnections = 0;

        if (_pausedTaskIds.contains(task.id)) {
          task.status = TaskStatus.paused;
          task.statusMessage = 'Paused (stream restarts on resume)';
          _emitChange();
          _scheduleQueueSave();
          _processQueue();
          return;
        }

        if (ReturnCode.isSuccess(rc)) {
          final out = File(task.outputPath);
          if (!await out.exists() || await out.length() < 32 * 1024) {
            task.status = TaskStatus.failed;
            task.statusMessage =
                'Stream produced an empty/invalid file (may be DRM or expired link)';
            _emitChange();
            _scheduleQueueSave();
            _processQueue();
            return;
          }
          await _finalizeOrConvert(task, finalOutputPath);
        } else if (ReturnCode.isCancel(rc)) {
          task.status = TaskStatus.cancelled;
          task.statusMessage = 'Cancelled';
          _emitChange();
          _scheduleQueueSave();
          _processQueue();
        } else {
          task.status = TaskStatus.failed;
          task.statusMessage =
              'Stream failed (may be DRM-encrypted or expired link)';
          _emitChange();
          _scheduleQueueSave();
          _processQueue();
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
        _emitChange();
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
      task.activeConnections = 0;
      final f = File(task.outputPath);
      if (await f.exists()) {
        task.bytesDownloaded = await f.length();
        task.totalBytes = task.bytesDownloaded;
      }
      if (!task.isAudio) {
        try {
          if ((task.video.durationSeconds ?? 0) <= 0 ||
              (task.video.width ?? 0) <= 0) {
            final probed = await _converter.inspectVideo(task.outputPath);
            if (probed != null) {
              task.video = task.video.copyWith(
                durationSeconds: probed.durationSeconds > 0
                    ? probed.durationSeconds
                    : task.video.durationSeconds,
                width: probed.width > 0 ? probed.width : task.video.width,
                height: probed.height > 0 ? probed.height : task.video.height,
              );
            }
          }
          if (task.thumbnailPath == null || task.thumbnailPath!.isEmpty) {
            final thumb = await _converter.extractThumbnail(task.outputPath);
            if (thumb != null) task.thumbnailPath = thumb;
          }
        } catch (_) {}
      }
      task.statusMessage = task.isAudio
          ? 'Saved in Downloads/Audio'
          : 'Saved in Downloads/${task.categoryFolder}';
      _emitChange();
      _scheduleQueueSave();
      _processQueue();
      return;
    }

    // Auto-convert downloaded file to the user's selected resolution
    task.status = TaskStatus.converting;
    task.progress = 0.0;
    task.statusMessage = 'Converting to ${target.id}...';
    _emitChange();
    _scheduleQueueSave();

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
        _emitChange();
      },
    );

    final tmp = File(task.outputPath);
    if (task.outputPath != finalOutputPath && await tmp.exists()) {
      await tmp.delete();
    }

    task.activeConnections = 0;
    if (result.success && result.outputPath != null) {
      task.outputPath = result.outputPath!;
      task.status = TaskStatus.completed;
      task.progress = 1.0;
      final outFile = File(task.outputPath);
      if (await outFile.exists()) {
        task.bytesDownloaded = await outFile.length();
        task.totalBytes = task.bytesDownloaded;
      }
      if (!task.isAudio) {
        try {
          final probed = await _converter.inspectVideo(task.outputPath);
          if (probed != null) {
            task.video = task.video.copyWith(
              durationSeconds: probed.durationSeconds > 0
                  ? probed.durationSeconds
                  : task.video.durationSeconds,
              width: probed.width > 0 ? probed.width : task.video.width,
              height: probed.height > 0 ? probed.height : task.video.height,
            );
          }
          final thumb = await _converter.extractThumbnail(task.outputPath);
          if (thumb != null) task.thumbnailPath = thumb;
        } catch (_) {}
      }
      task.statusMessage = 'Ready (${target.id} MP4)';
    } else if (result.cancelled) {
      task.status = TaskStatus.cancelled;
      task.statusMessage = 'Cancelled';
    } else {
      task.status = TaskStatus.failed;
      task.statusMessage = 'Convert failed: ${result.errorMessage}';
    }
    _emitChange();
    _scheduleQueueSave();
    _processQueue();
  }

}
