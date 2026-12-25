import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import 'local_video_player_screen.dart';

class _VideoClipRange {
  final double start;
  final double end;

  const _VideoClipRange(this.start, this.end);

  double get duration => (end - start).clamp(0.0, double.infinity);
}

/// Lightweight built-in video trim & clip editor.
/// Users can slice one or more clips to keep, remove unwanted parts,
/// render the final MP4 via FFmpeg, and auto-save it to the device Gallery.
class VideoClipEditorScreen extends StatefulWidget {
  final DownloadTaskItem task;
  final DownloadManager downloadManager;
  final void Function(String path)? onConvertRequested;

  const VideoClipEditorScreen({
    super.key,
    required this.task,
    required this.downloadManager,
    this.onConvertRequested,
  });

  @override
  State<VideoClipEditorScreen> createState() => _VideoClipEditorScreenState();
}

class _VideoClipEditorScreenState extends State<VideoClipEditorScreen> {
  bool _loading = true;
  bool _rendering = false;
  String? _error;
  String _statusText = '';
  double _totalDuration = 0;
  int _width = 0;
  int _height = 0;
  RangeValues _range = const RangeValues(0, 1);
  final List<_VideoClipRange> _keptClips = [];
  String? _renderedPath;
  bool _savedToGallery = false;

  @override
  void initState() {
    super.initState();
    _inspectSource();
  }

  Future<void> _inspectSource() async {
    final file = File(widget.task.outputPath);
    if (!await file.exists()) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Video file not found on device.';
      });
      return;
    }

    try {
      final session = await FFprobeKit.getMediaInformation(file.path);
      final info = session.getMediaInformation();
      double dur = double.tryParse(info?.getDuration() ?? '') ?? 0;
      int w = 0;
      int h = 0;
      if (info != null) {
        for (final s in info.getStreams()) {
          if (s.getType() == 'video' && w == 0) {
            w = s.getWidth() ?? 0;
            h = s.getHeight() ?? 0;
          }
        }
      }
      if (dur <= 0) {
        dur = widget.task.video.durationSeconds ?? 0;
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _totalDuration = dur;
        _width = w;
        _height = h;
        _range = RangeValues(0, dur > 0 ? dur : 1);
        if (dur <= 0) {
          _error = 'Could not detect video duration.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to inspect video: $e';
      });
    }
  }

  String _fmt(double seconds) {
    final clamped = seconds.clamp(0.0, double.infinity);
    final totalSec = clamped.floor();
    final tenths = ((clamped - totalSec) * 10).floor();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss.$tenths' : '$mm:$ss.$tenths';
  }

  void _nudgeRange({double startDelta = 0, double endDelta = 0}) {
    if (_totalDuration <= 0) return;
    final nextStart = (_range.start + startDelta).clamp(0.0, _range.end - 0.3);
    final nextEnd = (_range.end + endDelta).clamp(nextStart + 0.3, _totalDuration);
    setState(() => _range = RangeValues(nextStart, nextEnd));
  }

  void _addClip() {
    if (_totalDuration <= 0) return;
    final start = _range.start.clamp(0.0, _totalDuration);
    final end = _range.end.clamp(0.0, _totalDuration);
    if (end - start < 0.3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clip must be at least 0.3 seconds long.')),
      );
      return;
    }
    setState(() {
      _keptClips.add(_VideoClipRange(start, end));
      _renderedPath = null;
      _savedToGallery = false;
    });
  }

  /// Uses `-ss <start> -i <input> -t <duration>` for accurate cuts.
  /// Multi-clip segments force uniform H.264/AAC encoding so concat never breaks.
  Future<bool> _cutSegment(
    String inputPath,
    String outputPath,
    _VideoClipRange clip, {
    bool forceReencode = false,
  }) async {
    final start = clip.start.toStringAsFixed(2);
    final dur = clip.duration.toStringAsFixed(2);

    Future<bool> validOutput() async {
      final f = File(outputPath);
      return await f.exists() && await f.length() > 1024;
    }

    if (!forceReencode) {
      final copyCmd =
          '-ss $start -i "$inputPath" -t $dur -c copy -avoid_negative_ts make_zero -movflags +faststart -y "$outputPath"';
      final copySession = await FFmpegKit.execute(copyCmd);
      if (ReturnCode.isSuccess(await copySession.getReturnCode()) &&
          await validOutput()) {
        return true;
      }
      try {
        final partial = File(outputPath);
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
    }

    final encCmd =
        '-ss $start -i "$inputPath" -t $dur -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p -c:a aac -b:a 128k -movflags +faststart -y "$outputPath"';
    final encSession = await FFmpegKit.execute(encCmd);
    return ReturnCode.isSuccess(await encSession.getReturnCode()) &&
        await validOutput();
  }

  Future<bool> _saveVideoToGallery(String path) async {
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

  Future<void> _renderAndSave() async {
    if (_rendering || _totalDuration <= 0) return;
    final clips = _keptClips.isNotEmpty
        ? List<_VideoClipRange>.from(_keptClips)
        : [_VideoClipRange(_range.start, _range.end)];

    if (clips.any((c) => c.duration < 0.3)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Each clip must be at least 0.3 seconds long.')),
      );
      return;
    }

    setState(() {
      _rendering = true;
      _error = null;
      _renderedPath = null;
      _savedToGallery = false;
      _statusText = 'Preparing ${clips.length} clip(s)...';
    });

    Directory? tempDir;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final outDir = Directory('${docs.path}/vidbrowser_edited');
      if (!await outDir.exists()) {
        await outDir.create(recursive: true);
      }
      final baseName = File(widget.task.outputPath)
          .uri
          .pathSegments
          .last
          .replaceAll(RegExp(r'\.[^.]+$'), '');
      final outPath =
          '${outDir.path}/${baseName}_edited_${DateTime.now().millisecondsSinceEpoch}.mp4';

      bool ok = false;
      if (clips.length == 1) {
        if (!mounted) return;
        setState(() => _statusText = 'Trimming clip...');
        ok = await _cutSegment(widget.task.outputPath, outPath, clips.first);
      } else {
        tempDir = await Directory.systemTemp.createTemp('mb_clip_edit_');
        final segPaths = <String>[];
        for (int i = 0; i < clips.length; i++) {
          if (!mounted) return;
          setState(
            () => _statusText = 'Cutting clip ${i + 1} of ${clips.length}...',
          );
          final segPath = '${tempDir.path}/seg_$i.mp4';
          final cutOk = await _cutSegment(
            widget.task.outputPath,
            segPath,
            clips[i],
            forceReencode: true,
          );
          if (!cutOk) {
            throw Exception('Failed to cut clip ${i + 1}.');
          }
          segPaths.add(segPath);
        }

        if (!mounted) return;
        setState(() => _statusText = 'Merging kept clips...');
        final listFile = File('${tempDir.path}/concat_list.txt');
        final listContent = segPaths
            .map((p) => "file '${p.replaceAll("'", "'\\''")}'")
            .join('\n');
        await listFile.writeAsString(listContent);

        final copyConcatCmd =
            '-f concat -safe 0 -i "${listFile.path}" -c copy -movflags +faststart -y "$outPath"';
        final concatSession = await FFmpegKit.execute(copyConcatCmd);
        ok = ReturnCode.isSuccess(await concatSession.getReturnCode()) &&
            await File(outPath).exists() &&
            await File(outPath).length() > 1024;

        if (!ok) {
          final encConcatCmd =
              '-f concat -safe 0 -i "${listFile.path}" -c:v libx264 -preset veryfast -crf 23 -pix_fmt yuv420p -c:a aac -b:a 128k -movflags +faststart -y "$outPath"';
          final encSession = await FFmpegKit.execute(encConcatCmd);
          ok = ReturnCode.isSuccess(await encSession.getReturnCode()) &&
              await File(outPath).exists() &&
              await File(outPath).length() > 1024;
        }
      }

      if (!ok) {
        throw Exception('FFmpeg could not render the edited video.');
      }

      bool gallerySaved = false;
      if (Platform.isAndroid || Platform.isIOS) {
        if (!mounted) return;
        setState(() => _statusText = 'Saving to Gallery...');
        gallerySaved = await _saveVideoToGallery(outPath);
      }

      if (!mounted) return;
      setState(() {
        _rendering = false;
        _renderedPath = outPath;
        _savedToGallery = gallerySaved;
        _statusText = gallerySaved
            ? 'Rendered & saved to Gallery (Magic Browser).'
            : 'Rendered & saved inside app storage.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _rendering = false;
        _error = 'Render failed: $e';
        _statusText = '';
      });
    } finally {
      try {
        if (tempDir != null && await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  Future<void> _playRendered() async {
    final path = _renderedPath;
    if (path == null) return;
    final f = File(path);
    final size = await f.exists() ? await f.length() : 0;
    if (!mounted) return;
    final editedTitle = '${widget.task.displayLabel} (Edited)';
    final editedTask = DownloadTaskItem(
      id: 'edited_${DateTime.now().millisecondsSinceEpoch}',
      customName: editedTitle,
      video: DetectedVideo(
        url: 'file://$path',
        title: editedTitle,
        pageUrl: widget.task.video.pageUrl,
        streamType: StreamType.direct,
        mimeType: 'video/mp4',
        durationSeconds: _keptClips.isNotEmpty
            ? _keptClips.fold<double>(0, (s, c) => s + c.duration)
            : (_range.end - _range.start),
        width: _width > 0 ? _width : widget.task.video.width,
        height: _height > 0 ? _height : widget.task.video.height,
      ),
      outputPath: path,
      status: TaskStatus.completed,
      progress: 1.0,
      bytesDownloaded: size,
      totalBytes: size,
      savedToGallery: _savedToGallery,
    );
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocalVideoPlayerScreen(
          task: editedTask,
          downloadManager: widget.downloadManager,
          onConvertRequested: () {
            if (widget.onConvertRequested != null) {
              Navigator.of(context).pop();
              widget.onConvertRequested!(path);
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final keptTotal = _keptClips.fold<double>(0, (sum, c) => sum + c.duration);
    final divisions = _totalDuration > 1
        ? (_totalDuration * 2).round().clamp(2, 600)
        : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trim & Cut Video'),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.task.displayLabel,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Duration: ${_fmt(_totalDuration)}'
                            '${_width > 0 && _height > 0 ? ' • ${_width}x$_height' : ''}'
                            ' • ${widget.task.sizeSummary}',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                    ),
                  ],
                  if (_totalDuration > 0) ...[
                    const SizedBox(height: 20),
                    Text(
                      '1. Select Clip Range',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Start: ${_fmt(_range.start)}'),
                        Text(
                          'Selected: ${_fmt(_range.end - _range.start)}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: cs.primary,
                          ),
                        ),
                        Text('End: ${_fmt(_range.end)}'),
                      ],
                    ),
                    RangeSlider(
                      min: 0,
                      max: _totalDuration,
                      divisions: divisions,
                      values: _range,
                      labels: RangeLabels(_fmt(_range.start), _fmt(_range.end)),
                      onChanged: _rendering
                          ? null
                          : (vals) => setState(() => _range = vals),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Wrap(
                          spacing: 4,
                          children: [
                            ActionChip(
                              label: const Text('S -1s'),
                              onPressed: _rendering ? null : () => _nudgeRange(startDelta: -1),
                            ),
                            ActionChip(
                              label: const Text('S +1s'),
                              onPressed: _rendering ? null : () => _nudgeRange(startDelta: 1),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 4,
                          children: [
                            ActionChip(
                              label: const Text('E -1s'),
                              onPressed: _rendering ? null : () => _nudgeRange(endDelta: -1),
                            ),
                            ActionChip(
                              label: const Text('E +1s'),
                              onPressed: _rendering ? null : () => _nudgeRange(endDelta: 1),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _rendering ? null : _addClip,
                            icon: const Icon(Icons.add_circle_outline),
                            label: const Text('Keep This Clip'),
                          ),
                        ),
                        if (_keptClips.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: _rendering
                                ? null
                                : () => setState(() => _keptClips.clear()),
                            child: const Text('Clear'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      '2. Kept Clips (${_keptClips.length}${_keptClips.isNotEmpty ? ' • Total ${_fmt(keptTotal)}' : ''})',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    if (_keptClips.isEmpty)
                      Text(
                        'No clips added yet. Tap "Keep This Clip" to collect multiple clips, or render the selected range directly.',
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                      )
                    else
                      ...List.generate(_keptClips.length, (i) {
                        final clip = _keptClips[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 14,
                              child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                            ),
                            title: Text('${_fmt(clip.start)}  →  ${_fmt(clip.end)}'),
                            subtitle: Text('Length: ${_fmt(clip.duration)}'),
                            trailing: IconButton(
                              tooltip: 'Delete clip',
                              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                              onPressed: _rendering
                                  ? null
                                  : () => setState(() => _keptClips.removeAt(i)),
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 20),
                    if (_rendering) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      Text(
                        _statusText,
                        style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 12),
                    ],
                    FilledButton.icon(
                      onPressed: _rendering ? null : _renderAndSave,
                      icon: const Icon(Icons.content_cut_rounded),
                      label: Text(
                        _keptClips.length > 1
                            ? 'Render ${_keptClips.length} Clips & Save to Gallery'
                            : 'Trim & Save to Gallery',
                      ),
                    ),
                    if (_renderedPath != null) ...[
                      const SizedBox(height: 14),
                      Card(
                        color: cs.primaryContainer.withValues(alpha: 0.45),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.check_circle, color: cs.primary, size: 20),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _statusText,
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              FilledButton.tonalIcon(
                                onPressed: _playRendered,
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('Play Edited Video'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
      ),
    );
  }
}
