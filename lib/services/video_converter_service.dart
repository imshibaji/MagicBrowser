import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_models.dart';

class ConversionResult {
  final bool success;
  final bool cancelled;
  final String? outputPath;
  final String? errorMessage;

  const ConversionResult({
    required this.success,
    this.cancelled = false,
    this.outputPath,
    this.errorMessage,
  });
}

class VideoConverterService {
  int? _activeSessionId;

  Future<LocalMediaDetails?> inspectVideo(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return null;

    final session = await FFprobeKit.getMediaInformation(filePath);
    final info = session.getMediaInformation();
    if (info == null) return null;

    int width = 0;
    int height = 0;
    String videoCodec = 'unknown';
    String audioCodec = 'none';

    for (final stream in info.getStreams()) {
      final type = stream.getType();
      if (type == 'video' && width == 0) {
        width = stream.getWidth() ?? 0;
        height = stream.getHeight() ?? 0;
        videoCodec = stream.getCodec() ?? 'unknown';
      } else if (type == 'audio' && audioCodec == 'none') {
        audioCodec = stream.getCodec() ?? 'unknown';
      }
    }

    final durationStr = info.getDuration() ?? '0';
    final bitrateStr = info.getBitrate() ?? '0';
    final fileSize = await file.length();

    return LocalMediaDetails(
      filePath: filePath,
      fileName: file.uri.pathSegments.last,
      fileSizeBytes: fileSize,
      durationSeconds: double.tryParse(durationStr) ?? 0,
      width: width,
      height: height,
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      bitrateKbps: (int.tryParse(bitrateStr) ?? 0) ~/ 1000,
    );
  }

  /// Transcodes a local video file to any target resolution from 144p to 4K (2160p).
  /// Uses FFmpeg 9.1 compatible flags (H.264 / AAC / yuv420p / faststart).
  Future<ConversionResult> convertResolution({
    required String inputPath,
    required ResolutionPreset preset,
    required double totalDurationSeconds,
    String? explicitOutputPath,
    int? crfOverride,
    void Function(double progress, String detail)? onProgress,
  }) async {
    final String outPath;
    if (explicitOutputPath != null) {
      outPath = explicitOutputPath;
    } else {
      final baseDir = await getApplicationDocumentsDirectory();
      final outDir = Directory('${baseDir.path}/vidbrowser_converted');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
      final inputName = File(inputPath)
          .uri
          .pathSegments
          .last
          .replaceAll(RegExp(r'\.[^.]+$'), '');
      outPath =
          '${outDir.path}/${inputName}_${preset.id}_${DateTime.now().millisecondsSinceEpoch}.mp4';
    }

    final crf = (crfOverride ?? preset.defaultCrf).clamp(16, 35);

    final cmd = '-i "$inputPath" '
        '-vf "scale=-2:${preset.height}" '
        '-c:v libx264 -preset medium -crf $crf -pix_fmt yuv420p '
        '-maxrate ${preset.defaultVideoBitrateKbps}k '
        '-bufsize ${preset.defaultVideoBitrateKbps * 2}k '
        '-c:a aac -b:a ${preset.audioBitrateKbps}k '
        '-movflags +faststart '
        '-y "$outPath"';

    ConversionResult result = const ConversionResult(
      success: false,
      errorMessage: 'Conversion did not complete',
    );

    final session = await FFmpegKit.executeAsync(
      cmd,
      (completedSession) async {
        final rc = await completedSession.getReturnCode();
        _activeSessionId = null;

        if (ReturnCode.isSuccess(rc)) {
          result = ConversionResult(success: true, outputPath: outPath);
        } else if (ReturnCode.isCancel(rc)) {
          result = const ConversionResult(success: false, cancelled: true);
        } else {
          final failLog = await completedSession.getFailStackTrace();
          result = ConversionResult(
            success: false,
            errorMessage: failLog ?? 'FFmpeg returned non-zero code',
          );
        }
      },
      null,
      (statistics) {
        if (onProgress == null) return;
        final timeSec = statistics.getTime() / 1000.0;
        final speed = statistics.getSpeed();
        if (totalDurationSeconds > 0) {
          final p = (timeSec / totalDurationSeconds).clamp(0.0, 0.99);
          onProgress(
            p,
            '${(p * 100).toStringAsFixed(0)}% • ${speed.toStringAsFixed(1)}x speed',
          );
        } else {
          onProgress(0.0, '${timeSec.toStringAsFixed(1)}s processed');
        }
      },
    );

    _activeSessionId = session.getSessionId();

    while (_activeSessionId != null) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    return result;
  }


  /// Extracts a single JPEG thumbnail frame from a local video file.
  /// Tries at 1s first (better frame), falling back to 0s for very short clips.
  Future<String?> extractThumbnail(
    String videoPath, {
    String? explicitOutputPath,
  }) async {
    try {
      final file = File(videoPath);
      if (!await file.exists()) return null;
      final outPath = explicitOutputPath ??
          '${file.parent.path}/.thumb_${file.uri.pathSegments.last.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.jpg';

      final cmd1s =
          '-ss 00:00:01 -i "$videoPath" -frames:v 1 -vf "scale=320:-2" -q:v 5 -y "$outPath"';
      var session = await FFmpegKit.execute(cmd1s);
      var rc = await session.getReturnCode();
      var outFile = File(outPath);
      if (ReturnCode.isSuccess(rc) &&
          await outFile.exists() &&
          await outFile.length() > 512) {
        return outPath;
      }

      final cmd0s =
          '-ss 00:00:00 -i "$videoPath" -frames:v 1 -vf "scale=320:-2" -q:v 5 -y "$outPath"';
      session = await FFmpegKit.execute(cmd0s);
      rc = await session.getReturnCode();
      outFile = File(outPath);
      if (ReturnCode.isSuccess(rc) &&
          await outFile.exists() &&
          await outFile.length() > 512) {
        return outPath;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelActiveConversion() async {
    if (_activeSessionId != null) {
      await FFmpegKit.cancel(_activeSessionId!);
    }
  }

  Future<String?> saveConvertedToGallery(String path) async {
    try {
      final hasAccess = await Gal.hasPermission(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) return 'Gallery permission denied';
      }
      await Gal.putVideo(path, album: 'VidBrowser Converted');
      return null;
    } catch (e) {
      return 'Gallery export failed: $e';
    }
  }
}
