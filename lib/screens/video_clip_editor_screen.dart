import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import '../services/video_clip_render_service.dart';
import 'local_video_player_screen.dart';
import 'video_clip_editor_sheets.dart';
import 'video_clip_editor_widgets.dart';

/// Compact video editor with reliable JS playback controls (window.__ed*),
/// frame-by-frame stepping, real starting-frame thumbnails on every clip card,
/// Cut/Delete/Restore, and 120p–4K render export.
class VideoClipEditorScreen extends StatefulWidget {
  final DownloadTaskItem? task;
  final DownloadManager downloadManager;
  final void Function(String path)? onConvertRequested;

  const VideoClipEditorScreen({
    super.key,
    this.task,
    required this.downloadManager,
    this.onConvertRequested,
  });

  @override
  State<VideoClipEditorScreen> createState() => _VideoClipEditorScreenState();
}

class _VideoClipEditorScreenState extends State<VideoClipEditorScreen> {
  DownloadTaskItem? _activeTask;
  HttpServer? _server;
  String? _playerUrl;
  InAppWebViewController? _playerController;
  Timer? _pollTimer;

  bool _loading = true;
  bool _rendering = false;
  bool _isPlaying = false;
  String? _error;
  String _statusText = '';
  double _totalDuration = 0;
  double _position = 0;
  double _fps = 30.0;
  int _width = 0;
  int _height = 0;
  final List<ClipSegment> _clips = [];
  EditorRenderPreset _renderPreset = EditorRenderPreset.original;
  String? _renderedPath;
  bool _savedToGallery = false;

  @override
  void initState() {
    super.initState();
    _activeTask = widget.task;
    _initEditor();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _playerController = null;
    _server?.close(force: true);
    super.dispose();
  }

  String _mimeForPath(String path) {
    final l = path.toLowerCase();
    if (l.endsWith('.webm')) return 'video/webm';
    if (l.endsWith('.mkv')) return 'video/x-matroska';
    if (l.endsWith('.mov')) return 'video/quicktime';
    if (l.endsWith('.mp3')) return 'audio/mpeg';
    if (l.endsWith('.m4a')) return 'audio/mp4';
    if (l.endsWith('.aac')) return 'audio/aac';
    if (l.endsWith('.ogg')) return 'audio/ogg';
    if (l.endsWith('.wav')) return 'audio/wav';
    if (l.endsWith('.flac')) return 'audio/flac';
    return 'video/mp4';
  }

  double _parseFps(String? raw) {
    if (raw == null || raw.isEmpty) return 30.0;
    if (raw.contains('/')) {
      final parts = raw.split('/');
      final numVal = double.tryParse(parts[0]) ?? 0;
      final denVal = double.tryParse(parts[1]) ?? 1;
      if (numVal > 0 && denVal > 0) {
        final v = numVal / denVal;
        if (v >= 10 && v <= 120) return v;
      }
    }
    final single = double.tryParse(raw) ?? 30.0;
    return (single >= 10 && single <= 120) ? single : 30.0;
  }

  Future<void> _initEditor() async {
    final task = _activeTask;
    if (task == null) {
      if (mounted) setState(() { _loading = false; _error = null; });
      return;
    }
    final file = File(task.outputPath);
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
      double fps = 30.0;
      if (info != null) {
        for (final s in info.getStreams()) {
          if (s.getType() == 'video' && w == 0) {
            w = s.getWidth() ?? 0;
            h = s.getHeight() ?? 0;
            fps = _parseFps(s.getAverageFrameRate() ?? s.getRealFrameRate());
          }
        }
      }
      if (dur <= 0) dur = task.video.durationSeconds ?? 0;
      await _startLocalServer(file);
      final firstThumb = VideoClipRenderService.isAudioPath(file.path)
          ? null
          : await VideoClipRenderService.extractFrameThumbnail(file.path, 0.0);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _totalDuration = dur;
        _width = w;
        _height = h;
        _fps = fps;
        _clips
          ..clear()
          ..add(ClipSegment(start: 0, end: dur > 0 ? dur : 1, thumbnailPath: firstThumb));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to inspect video: $e';
      });
    }
  }

  Future<void> _startLocalServer(File file) async {
    final fileLength = await file.length();
    final mime = _mimeForPath(file.path);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    server.listen((HttpRequest req) async {
      try {
        if (req.uri.path == '/video') {
          final range = req.headers.value(HttpHeaders.rangeHeader);
          req.response.headers.set(HttpHeaders.contentTypeHeader, mime);
          req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
          if (range != null && range.startsWith('bytes=')) {
            final parts = range.substring(6).split('-');
            final start = (int.tryParse(parts[0]) ?? 0).clamp(0, fileLength > 0 ? fileLength - 1 : 0);
            final end = (parts.length > 1 && parts[1].isNotEmpty)
                ? (int.tryParse(parts[1]) ?? fileLength - 1)
                : fileLength - 1;
            final safeEnd = end.clamp(start, fileLength - 1);
            req.response.statusCode = HttpStatus.partialContent;
            req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$safeEnd/$fileLength');
            req.response.headers.contentLength = (safeEnd - start) + 1;
            await req.response.addStream(file.openRead(start, safeEnd + 1)).catchError((_) {});
          } else {
            req.response.statusCode = HttpStatus.ok;
            req.response.headers.contentLength = fileLength;
            await req.response.addStream(file.openRead()).catchError((_) {});
          }
        } else {
          req.response.headers.contentType = ContentType.html;
          req.response.write(
            '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">'
            '<style>html,body{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden;display:flex;align-items:center;justify-content:center;}'
            'video{width:100%;height:100%;object-fit:contain;background:#000;}</style></head>'
            '<body><video id="v" src="/video" playsinline preload="auto"></video>'
            '<script>'
            'const el=document.getElementById("v");'
            'window.__edState=function(){return {t:el.currentTime||0,d:isFinite(el.duration)?el.duration:0,p:!el.paused&&!el.ended};};'
            'window.__edToggle=function(){if(el.paused||el.ended){el.play().catch(function(){});return true;}else{el.pause();return false;}};'
            'window.__edStop=function(){el.pause();el.currentTime=0;return {t:0,p:false};};'
            'window.__edSeek=function(sec){var d=isFinite(el.duration)?el.duration:sec;el.currentTime=Math.max(0,Math.min(sec,d));return el.currentTime;};'
            '</script></body></html>',
          );
        }
        await req.response.close().catchError((_) {});
      } catch (_) {
        try { await req.response.close(); } catch (_) {}
      }
    }, onError: (_) {});
    _playerUrl = 'http://127.0.0.1:${server.port}/';
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 220), (_) async {
      final c = _playerController;
      if (!mounted || c == null) return;
      try {
        final res = await c.evaluateJavascript(source: 'window.__edState ? window.__edState() : null');
        if (!mounted || res is! Map) return;
        final t = (res['t'] as num?)?.toDouble() ?? 0;
        final d = (res['d'] as num?)?.toDouble() ?? 0;
        final p = res['p'] == true;
        final durChanged = _totalDuration <= 0 && d > 0;
        if ((t - _position).abs() >= 0.05 || p != _isPlaying || durChanged) {
          setState(() {
            _position = t;
            _isPlaying = p;
            if (durChanged) {
              _totalDuration = d;
              if (_clips.length == 1 && _clips.first.end <= 1) {
                _clips[0] = ClipSegment(start: 0, end: d, thumbnailPath: _clips[0].thumbnailPath);
              }
            }
          });
        }
      } catch (_) {}
    });
  }

  Future<void> _seekTo(double seconds) async {
    final target = _totalDuration > 0
        ? seconds.clamp(0.0, _totalDuration)
        : seconds.clamp(0.0, double.infinity);
    setState(() => _position = target.toDouble());
    try {
      await _playerController?.evaluateJavascript(
        source: 'window.__edSeek ? window.__edSeek(${target.toDouble()}) : 0',
      );
    } catch (_) {}
  }

  Future<void> _togglePlay() async {
    try {
      final res = await _playerController?.evaluateJavascript(
        source: 'window.__edToggle ? window.__edToggle() : false',
      );
      if (mounted && res is bool) setState(() => _isPlaying = res);
    } catch (_) {}
  }

  Future<void> _stop() async {
    try {
      await _playerController?.evaluateJavascript(
        source: 'window.__edStop ? window.__edStop() : null',
      );
    } catch (_) {}
    if (mounted) {
      setState(() {
        _isPlaying = false;
        _position = 0;
      });
    }
  }

  Future<void> _stepFrame(int dir) async {
    final delta = (dir / _fps);
    if (_isPlaying) {
      await _togglePlay();
    }
    await _seekTo(_position + delta);
  }

  int _activeClipIndex() {
    for (int i = 0; i < _clips.length; i++) {
      if (_position >= _clips[i].start - 0.05 && _position <= _clips[i].end + 0.05) {
        return i;
      }
    }
    return 0;
  }

  void _jumpPrevClip() {
    if (_clips.isEmpty) return;
    final idx = _activeClipIndex();
    final cur = _clips[idx];
    if (_position - cur.start > 0.4) {
      _seekTo(cur.start);
    } else if (idx > 0) {
      _seekTo(_clips[idx - 1].start);
    } else {
      _seekTo(0);
    }
  }

  void _jumpNextClip() {
    if (_clips.isEmpty) return;
    final idx = _activeClipIndex();
    if (idx < _clips.length - 1) {
      _seekTo(_clips[idx + 1].start);
    } else {
      _seekTo(_totalDuration);
    }
  }

  Future<void> _splitAtPlayhead() async {
    final t = _position;
    final idx = _clips.indexWhere((c) => t > c.start + 0.25 && t < c.end - 0.25);
    if (idx < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Move playhead inside a clip (0.25s from edge) to cut.'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }
    final target = _clips[idx];
    final secondClip = ClipSegment(start: t, end: target.end, deleted: target.deleted);
    setState(() {
      _clips.replaceRange(idx, idx + 1, [
        ClipSegment(start: target.start, end: t, deleted: target.deleted, thumbnailPath: target.thumbnailPath),
        secondClip,
      ]);
      _renderedPath = null;
    });
    final activePath = _activeTask?.outputPath ?? '';
    final thumb = VideoClipRenderService.isAudioPath(activePath)
        ? null
        : await VideoClipRenderService.extractFrameThumbnail(activePath, t);
    if (!mounted || thumb == null) return;
    setState(() => secondClip.thumbnailPath = thumb);
  }

  Future<void> _switchToTask(DownloadTaskItem next) async {
    _pollTimer?.cancel();
    _playerController = null;
    await _server?.close(force: true);
    _server = null;
    if (!mounted) return;
    setState(() {
      _activeTask = next;
      _playerUrl = null;
      _loading = true;
      _isPlaying = false;
      _error = null;
      _statusText = '';
      _totalDuration = 0;
      _position = 0;
      _width = 0;
      _height = 0;
      _clips.clear();
      _renderedPath = null;
      _savedToGallery = false;
    });
    await _initEditor();
  }

  Future<void> _showOpenVideoSheet() async {
    final chosen = await showOpenVideoSheet(
      context: context,
      downloadManager: widget.downloadManager,
      currentPath: _activeTask?.outputPath,
    );
    if (chosen != null) {
      await _switchToTask(chosen);
    }
  }

  Future<void> _showRenderSheet() async {
    final kept = _clips.where((c) => !c.deleted).toList();
    if (kept.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keep at least 1 clip before rendering.')),
      );
      return;
    }

    final chosen = await showRenderPresetSheet(
      context: context,
      initialPreset: _renderPreset,
      clipCount: kept.length,
    );

    if (chosen == null) return;
    setState(() {
      _renderPreset = chosen;
      _rendering = true;
      _error = null;
      _renderedPath = null;
      _savedToGallery = false;
      _statusText = 'Starting render...';
    });

    final result = await VideoClipRenderService.renderClips(
      sourcePath: (_activeTask?.outputPath ?? ''),
      keptClips: kept,
      preset: chosen,
      onStatus: (msg) {
        if (mounted) setState(() => _statusText = msg);
      },
    );

    if (!mounted) return;
    setState(() {
      _rendering = false;
      if (result.success) {
        _renderedPath = result.outputPath;
        _savedToGallery = result.savedToGallery;
        final fileName = File(result.outputPath!).uri.pathSegments.last;
        _statusText = result.savedToGallery
            ? 'Saved to Gallery as $fileName'
            : 'Saved as $fileName';
      } else {
        _error = result.error ?? 'Render failed.';
        _statusText = '';
      }
    });
  }

  Future<void> _playRendered() async {
    final path = _renderedPath;
    if (path == null) return;
    final f = File(path);
    final size = await f.exists() ? await f.length() : 0;
    if (!mounted) return;
    final fileName = f.uri.pathSegments.last;
    final editedTask = DownloadTaskItem(
      id: 'edited_${DateTime.now().millisecondsSinceEpoch}',
      customName: fileName,
      video: DetectedVideo(
        url: 'file://$path',
        title: fileName,
        pageUrl: (_activeTask?.video.pageUrl ?? ''),
        streamType: StreamType.direct,
        mimeType: 'video/mp4',
        durationSeconds: _clips.where((c) => !c.deleted).fold<double>(0, (s, c) => s + c.duration),
        width: _width > 0 ? _width : _activeTask?.video.width,
        height: _height > 0 ? _height : _activeTask?.video.height,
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
    final keptCount = _clips.where((c) => !c.deleted).length;
    final activeIdx = _activeClipIndex();

    return Scaffold(
      appBar: AppBar(
        title: Text((_activeTask?.displayLabel ?? 'Video Editor'), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Open video or audio',
            icon: const Icon(Icons.folder_open_rounded),
            onPressed: _rendering ? null : _showOpenVideoSheet,
          ),
          FilledButton.tonalIcon(
            onPressed: _rendering || _loading || _activeTask == null ? null : _showRenderSheet,
            icon: const Icon(Icons.save_alt_rounded, size: 17),
            label: const Text('Render'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : (_activeTask == null
                ? Center(
                    child: FilledButton.icon(
                      onPressed: _showOpenVideoSheet,
                      icon: const Icon(Icons.folder_open_rounded),
                      label: const Text('Open Video or Audio'),
                    ),
                  )
                : Column(
                children: [
                  Expanded(
                    flex: 5,
                    child: Container(
                      width: double.infinity,
                      color: Colors.black,
                      child: _playerUrl == null
                          ? Center(child: Text(_error ?? 'Unable to load preview.', style: const TextStyle(color: Colors.white70)))
                          : InAppWebView(
                              initialUrlRequest: URLRequest(url: WebUri(_playerUrl!)),
                              initialSettings: InAppWebViewSettings(
                                javaScriptEnabled: true,
                                mediaPlaybackRequiresUserGesture: false,
                                allowsInlineMediaPlayback: true,
                              ),
                              onWebViewCreated: (c) {
                                _playerController = c;
                                _startPolling();
                              },
                            ),
                    ),
                  ),
                  ClipEditorTransportBar(
                    isPlaying: _isPlaying,
                    rendering: _rendering,
                    position: _position,
                    totalDuration: _totalDuration,
                    keptCount: keptCount,
                    totalClips: _clips.length,
                    onSeek: _seekTo,
                    onTogglePlay: _togglePlay,
                    onStop: _stop,
                    onStepFrame: _stepFrame,
                    onPrevClip: _jumpPrevClip,
                    onNextClip: _jumpNextClip,
                    onSplit: _splitAtPlayhead,
                  ),
                  const SizedBox(height: 6),
                  ClipCardsStrip(
                    clips: _clips,
                    activeIndex: activeIdx,
                    rendering: _rendering,
                    onTapClip: (clip) => _seekTo(clip.start),
                    onToggleDelete: (clip) => setState(() => clip.deleted = !clip.deleted),
                  ),
                  if (_rendering || _error != null || _renderedPath != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                      child: Column(
                        children: [
                          if (_rendering) ...[
                            const LinearProgressIndicator(),
                            const SizedBox(height: 4),
                            Text(_statusText, style: const TextStyle(fontSize: 11.5)),
                          ] else if (_error != null)
                            Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 11.5))
                          else if (_renderedPath != null)
                            Row(
                              children: [
                                Icon(Icons.check_circle, color: cs.primary, size: 17),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(_statusText, style: const TextStyle(fontSize: 11.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ),
                                TextButton.icon(
                                  onPressed: _playRendered,
                                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                                  label: const Text('Play'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                ],
              )),
      ),
    );
  }
}
