import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

class ClipSegment {
  final double start;
  final double end;
  bool deleted;
  String? thumbnailPath;

  ClipSegment({
    required this.start,
    required this.end,
    this.deleted = false,
    this.thumbnailPath,
  });

  double get duration => (end - start).clamp(0.0, double.infinity);
}

class EditorRenderPreset {
  final String id;
  final String label;
  final int? height;
  final int videoBitrateKbps;
  final int audioBitrateKbps;

  const EditorRenderPreset({
    required this.id,
    required this.label,
    required this.height,
    this.videoBitrateKbps = 0,
    this.audioBitrateKbps = 128,
  });

  static const EditorRenderPreset original = EditorRenderPreset(
    id: 'original',
    label: 'Original',
    height: null,
  );

  static const List<EditorRenderPreset> all = [
    original,
    EditorRenderPreset(id: '120p', label: '120p', height: 120, videoBitrateKbps: 120, audioBitrateKbps: 64),
    EditorRenderPreset(id: '144p', label: '144p', height: 144, videoBitrateKbps: 150, audioBitrateKbps: 64),
    EditorRenderPreset(id: '240p', label: '240p', height: 240, videoBitrateKbps: 350, audioBitrateKbps: 64),
    EditorRenderPreset(id: '360p', label: '360p', height: 360, videoBitrateKbps: 700, audioBitrateKbps: 96),
    EditorRenderPreset(id: '480p', label: '480p', height: 480, videoBitrateKbps: 1200, audioBitrateKbps: 128),
    EditorRenderPreset(id: '720p', label: '720p HD', height: 720, videoBitrateKbps: 2800, audioBitrateKbps: 128),
    EditorRenderPreset(id: '1080p', label: '1080p FHD', height: 1080, videoBitrateKbps: 5500, audioBitrateKbps: 160),
    EditorRenderPreset(id: '1440p', label: '1440p 2K', height: 1440, videoBitrateKbps: 10000, audioBitrateKbps: 192),
    EditorRenderPreset(id: '2160p', label: '4K (2160p)', height: 2160, videoBitrateKbps: 20000, audioBitrateKbps: 192),
  ];
}

class ClipRenderOutput {
  final bool success;
  final String? outputPath;
  final bool savedToGallery;
  final String? error;

  const ClipRenderOutput({
    required this.success,
    this.outputPath,
    this.savedToGallery = false,
    this.error,
  });
}

class VideoClipRenderService {
  VideoClipRenderService._();

  static bool isAudioPath(String path) {
    final l = path.toLowerCase();
    return l.endsWith('.mp3') ||
        l.endsWith('.m4a') ||
        l.endsWith('.aac') ||
        l.endsWith('.ogg') ||
        l.endsWith('.wav') ||
        l.endsWith('.flac');
  }

  /// Extracts a single JPEG frame thumbnail at [atSeconds] for clip card previews.
  static Future<String?> extractFrameThumbnail(
    String sourcePath,
    double atSeconds,
  ) async {
    try {
      final tmp = await getTemporaryDirectory();
      final dir = Directory('${tmp.path}/mb_clip_thumbs');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = (atSeconds * 100).round();
      final hash = sourcePath.hashCode.abs();
      final outPath = '${dir.path}/f_${hash}_$stamp.jpg';
      final f = File(outPath);
      if (await f.exists() && await f.length() > 256) return outPath;
      final t = atSeconds.clamp(0.0, double.infinity).toStringAsFixed(2);
      final cmd =
          '-ss $t -i "$sourcePath" -frames:v 1 -vf "scale=180:-1" -q:v 4 -y "$outPath"';
      final s = await FFmpegKit.execute(cmd);
      if (ReturnCode.isSuccess(await s.getReturnCode()) &&
          await f.exists() &&
          await f.length() > 256) {
        return outPath;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Uses original file name; appends `_edited` (or `_edited_2`, ...) only if a file collides.
  static Future<String> resolveOutputPath(String sourcePath) async {
    final docs = await getApplicationDocumentsDirectory();
    final outDir = Directory('${docs.path}/vidbrowser_edited');
    if (!await outDir.exists()) {
      await outDir.create(recursive: true);
    }
    final rawName = File(sourcePath).uri.pathSegments.last;
    final baseName = rawName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final safeBase = baseName.isEmpty ? 'video' : baseName;

    final sourceFile = File(sourcePath);
    final outExt = isAudioPath(sourcePath)
        ? (rawName.toLowerCase().endsWith('.mp3') ? '.mp3' : '.m4a')
        : '.mp4';
    String candidate = '${outDir.path}/$safeBase$outExt';
    if (candidate == sourceFile.path || await File(candidate).exists()) {
      candidate = '${outDir.path}/${safeBase}_edited$outExt';
      int idx = 2;
      while (await File(candidate).exists()) {
        candidate = '${outDir.path}/${safeBase}_edited_$idx$outExt';
        idx++;
      }
    }
    return candidate;
  }

  static Future<bool> _validFile(String path) async {
    final f = File(path);
    return await f.exists() && await f.length() > 1024;
  }

  static Future<bool> _cutSegment(
    String inputPath,
    String outputPath,
    ClipSegment seg, {
    required bool forceReencode,
    EditorRenderPreset preset = EditorRenderPreset.original,
  }) async {
    final start = seg.start.toStringAsFixed(2);
    final dur = seg.duration.toStringAsFixed(2);

    if (!forceReencode && preset.height == null) {
      final copyCmd =
          '-ss $start -i "$inputPath" -t $dur -c copy -avoid_negative_ts make_zero -movflags +faststart -y "$outputPath"';
      final s = await FFmpegKit.execute(copyCmd);
      if (ReturnCode.isSuccess(await s.getReturnCode()) &&
          await _validFile(outputPath)) {
        return true;
      }
      try {
        final partial = File(outputPath);
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
    }

    final vf = preset.height != null ? '-vf "scale=-2:${preset.height}" ' : '';
    final br = preset.videoBitrateKbps > 0
        ? '-maxrate ${preset.videoBitrateKbps}k -bufsize ${preset.videoBitrateKbps * 2}k '
        : '';
    final isAudio = isAudioPath(inputPath);
    final encCmd = isAudio
        ? (outputPath.toLowerCase().endsWith('.mp3')
            ? '-ss $start -i "$inputPath" -t $dur -vn -c:a libmp3lame -b:a ${preset.audioBitrateKbps}k -y "$outputPath"'
            : '-ss $start -i "$inputPath" -t $dur -vn -c:a aac -b:a ${preset.audioBitrateKbps}k -movflags +faststart -y "$outputPath"')
        : '-ss $start -i "$inputPath" -t $dur $vf-c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p $br-c:a aac -b:a ${preset.audioBitrateKbps}k -movflags +faststart -y "$outputPath"';
    final es = await FFmpegKit.execute(encCmd);
    return ReturnCode.isSuccess(await es.getReturnCode()) &&
        await _validFile(outputPath);
  }

  static Future<bool> saveToGallery(String path) async {
    if (!Platform.isAndroid && !Platform.isIOS) return false;
    try {
      final hasAccess = await Gal.hasPermission(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) return false;
      }
      await Gal.putVideo(path, album: 'Magic Browser');
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<ClipRenderOutput> renderClips({
    required String sourcePath,
    required List<ClipSegment> keptClips,
    required EditorRenderPreset preset,
    void Function(String status)? onStatus,
  }) async {
    if (keptClips.isEmpty) {
      return const ClipRenderOutput(
        success: false,
        error: 'No clips kept to render.',
      );
    }

    Directory? tempDir;
    try {
      final outPath = await resolveOutputPath(sourcePath);
      bool ok = false;

      if (keptClips.length == 1) {
        onStatus?.call(
          preset.height == null
              ? 'Rendering clip...'
              : 'Rendering clip (${preset.label})...',
        );
        ok = await _cutSegment(
          sourcePath,
          outPath,
          keptClips.first,
          forceReencode: preset.height != null,
          preset: preset,
        );
      } else {
        tempDir = await Directory.systemTemp.createTemp('mb_clip_edit_');
        final segPaths = <String>[];
        for (int i = 0; i < keptClips.length; i++) {
          onStatus?.call('Cutting clip ${i + 1} of ${keptClips.length}...');
          final segExt = isAudioPath(sourcePath) ? (outPath.toLowerCase().endsWith('.mp3') ? '.mp3' : '.m4a') : '.mp4';
          final segPath = '${tempDir.path}/seg_$i$segExt';
          final cutOk = await _cutSegment(
            sourcePath,
            segPath,
            keptClips[i],
            forceReencode: true,
            preset: preset,
          );
          if (!cutOk) {
            return ClipRenderOutput(
              success: false,
              error: 'Failed to cut clip ${i + 1}.',
            );
          }
          segPaths.add(segPath);
        }

        onStatus?.call('Merging ${keptClips.length} clips...');
        final listFile = File('${tempDir.path}/concat_list.txt');
        await listFile.writeAsString(
          segPaths.map((p) => "file '${p.replaceAll("'", "'\\''")}'").join('\n'),
        );

        final copyConcat =
            '-f concat -safe 0 -i "${listFile.path}" -c copy -movflags +faststart -y "$outPath"';
        final cs = await FFmpegKit.execute(copyConcat);
        ok = ReturnCode.isSuccess(await cs.getReturnCode()) &&
            await _validFile(outPath);

        if (!ok) {
          final encConcat =
              '-f concat -safe 0 -i "${listFile.path}" -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p -c:a aac -b:a ${preset.audioBitrateKbps}k -movflags +faststart -y "$outPath"';
          final es = await FFmpegKit.execute(encConcat);
          ok = ReturnCode.isSuccess(await es.getReturnCode()) &&
              await _validFile(outPath);
        }
      }

      if (!ok) {
        return const ClipRenderOutput(
          success: false,
          error: 'FFmpeg could not render the edited video.',
        );
      }

      bool savedGallery = false;
      if (!isAudioPath(outPath)) {
        onStatus?.call('Saving to Gallery...');
        savedGallery = await saveToGallery(outPath);
      }
      return ClipRenderOutput(
        success: true,
        outputPath: outPath,
        savedToGallery: savedGallery,
      );
    } catch (e) {
      return ClipRenderOutput(success: false, error: 'Render failed: $e');
    } finally {
      try {
        if (tempDir != null && await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }
}
