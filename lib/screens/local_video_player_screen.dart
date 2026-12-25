import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import 'video_clip_editor_screen.dart';

/// Cross-platform built-in video player for downloaded files.
/// Compact single-line controls + safe manual rotate/fullscreen toggle
/// (strictly for downloaded videos, never affecting browser WebView).
class LocalVideoPlayerScreen extends StatefulWidget {
  final DownloadTaskItem task;
  final DownloadManager downloadManager;
  final VoidCallback onConvertRequested;

  const LocalVideoPlayerScreen({
    super.key,
    required this.task,
    required this.downloadManager,
    required this.onConvertRequested,
  });

  @override
  State<LocalVideoPlayerScreen> createState() => _LocalVideoPlayerScreenState();
}

class _LocalVideoPlayerScreenState extends State<LocalVideoPlayerScreen>
    with WidgetsBindingObserver {
  HttpServer? _server;
  String? _playerUrl;
  String? _error;
  double _playbackRate = 1.0;
  InAppWebViewController? _controller;
  Timer? _positionTimer;
  double _positionSeconds = 0;
  double _durationSeconds = 0;
  bool _isDisposed = false;
  bool _isRotatedFullscreen = false;
  int _webViewGeneration = 0;

  String _mimeForPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    return 'video/mp4';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startLocalServer();
  }

  Future<void> _setOrientationSafe(bool landscape) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      if (landscape) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    } catch (_) {}
  }

  Future<void> _toggleRotateFullscreen() async {
    final next = !_isRotatedFullscreen;
    setState(() => _isRotatedFullscreen = next);
    await _setOrientationSafe(next);
  }

  Future<void> _startLocalServer() async {
    try {
      final file = File(widget.task.outputPath);
      if (!await file.exists()) {
        if (mounted) setState(() => _error = 'Video file not found on device.');
        return;
      }

      final fileLength = await file.length();
      final mime = _mimeForPath(file.path);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;

      server.listen(
        (HttpRequest request) async {
          try {
            if (request.uri.path == '/video') {
              final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
              request.response.headers.set(HttpHeaders.contentTypeHeader, mime);
              request.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
              request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');

              if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
                final parts = rangeHeader.substring(6).split('-');
                final start = (int.tryParse(parts[0]) ?? 0)
                    .clamp(0, fileLength > 0 ? fileLength - 1 : 0);
                final end = (parts.length > 1 && parts[1].isNotEmpty)
                    ? (int.tryParse(parts[1]) ?? fileLength - 1)
                    : fileLength - 1;
                final safeEnd = end.clamp(start, fileLength - 1);
                request.response.statusCode = HttpStatus.partialContent;
                request.response.headers.set(
                  HttpHeaders.contentRangeHeader,
                  'bytes $start-$safeEnd/$fileLength',
                );
                request.response.headers.contentLength = (safeEnd - start) + 1;
                await request.response
                    .addStream(file.openRead(start, safeEnd + 1))
                    .catchError((_) {});
              } else {
                request.response.statusCode = HttpStatus.ok;
                request.response.headers.contentLength = fileLength;
                await request.response.addStream(file.openRead()).catchError((_) {});
              }
            } else {
              request.response.headers.contentType = ContentType.html;
              request.response.write('''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
  <style>
    * { box-sizing: border-box; }
    html, body { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; display: flex; align-items: center; justify-content: center; overflow: hidden; }
    video { width: 100%; height: 100%; max-width: 100vw; max-height: 100vh; object-fit: contain; background: #000; }
  </style>
</head>
<body>
  <video id="player" src="/video" controls autoplay playsinline preload="metadata"></video>
  <script>
    const el = document.getElementById('player');
    window.__lpState = function() { return { t: el.currentTime || 0, d: isFinite(el.duration) ? el.duration : 0 }; };
    window.__lpSeek = function(s) { var d = isFinite(el.duration) ? el.duration : s; el.currentTime = Math.max(0, Math.min(s, d)); };
    window.__lpSpeed = function(r) { el.playbackRate = r; };
  </script>
</body>
</html>
''');
            }
            await request.response.close().catchError((_) {});
          } catch (_) {
            try { await request.response.close(); } catch (_) {}
          }
        },
        onError: (_) {},
      );

      if (!mounted) return;
      setState(() => _playerUrl = 'http://127.0.0.1:${server.port}/');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not start player: $e');
    }
  }

  void _startPositionPolling() {
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 550), (_) async {
      if (_isDisposed || !mounted || _controller == null) return;
      try {
        final result = await _controller?.evaluateJavascript(
          source: 'window.__lpState ? window.__lpState() : null',
        );
        if (!mounted || _isDisposed || result is! Map) return;
        final t = (result['t'] as num?)?.toDouble() ?? 0;
        final d = (result['d'] as num?)?.toDouble() ?? 0;
        if ((t - _positionSeconds).abs() >= 0.4 || (d - _durationSeconds).abs() >= 0.5) {
          setState(() {
            _positionSeconds = t;
            _durationSeconds = d;
          });
        }
      } catch (_) {}
    });
  }

  Future<void> _seekTo(double seconds) async {
    final target = _durationSeconds > 0
        ? seconds.clamp(0.0, _durationSeconds)
        : seconds.clamp(0.0, double.infinity);
    setState(() => _positionSeconds = target.toDouble());
    try {
      await _controller?.evaluateJavascript(
        source: 'window.__lpSeek ? window.__lpSeek(${target.toDouble()}) : null',
      );
    } catch (_) {}
  }

  Future<void> _setSpeed(double rate) async {
    setState(() => _playbackRate = rate);
    try {
      await _controller?.evaluateJavascript(
        source: 'window.__lpSpeed ? window.__lpSpeed($rate) : null',
      );
    } catch (_) {}
  }

  String _formatTime(double seconds) {
    final total = seconds.round().clamp(0, 1 << 62);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  Future<void> _recoverFromRendererCrash() async {
    if (_isDisposed || !mounted || _playerUrl == null) return;
    setState(() {
      _controller = null;
      _webViewGeneration++;
    });
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _positionTimer?.cancel();
    _controller = null;
    _server?.close(force: true);
    if (_isRotatedFullscreen) {
      _setOrientationSafe(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;

    return PopScope(
      canPop: !_isRotatedFullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isRotatedFullscreen) {
          _toggleRotateFullscreen();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        appBar: _isRotatedFullscreen
            ? null
            : AppBar(
                toolbarHeight: 46,
                backgroundColor: const Color(0xFF111216),
                foregroundColor: Colors.white,
                title: Text(
                  task.displayLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                actions: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Trim & cut video',
                    icon: const Icon(Icons.content_cut_rounded, size: 19),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => VideoClipEditorScreen(
                            task: task,
                            downloadManager: widget.downloadManager,
                          ),
                        ),
                      );
                    },
                  ),
                  PopupMenuButton<double>(
                    tooltip: 'Playback speed',
                    initialValue: _playbackRate,
                    onSelected: _setSpeed,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 0.5, child: Text('0.5×')),
                      PopupMenuItem(value: 0.75, child: Text('0.75×')),
                      PopupMenuItem(value: 1.0, child: Text('1.0×')),
                      PopupMenuItem(value: 1.25, child: Text('1.25×')),
                      PopupMenuItem(value: 1.5, child: Text('1.5×')),
                      PopupMenuItem(value: 2.0, child: Text('2.0×')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Center(
                        child: Text(
                          '${_playbackRate}×',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
        body: Column(
          children: [
            Expanded(
              child: ColoredBox(
                color: Colors.black,
                child: _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      )
                    : _playerUrl == null
                        ? const Center(child: CircularProgressIndicator())
                        : Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                child: InAppWebView(
                                  key: ValueKey('local_player_$_webViewGeneration'),
                                  initialUrlRequest: URLRequest(url: WebUri(_playerUrl!)),
                                  initialSettings: InAppWebViewSettings(
                                    javaScriptEnabled: true,
                                    mediaPlaybackRequiresUserGesture: false,
                                    allowsInlineMediaPlayback: true,
                                    useHybridComposition: false,
                                    transparentBackground: false,
                                    disableContextMenu: true,
                                    allowsBackForwardNavigationGestures: false,
                                    supportZoom: false,
                                  ),
                                  onWebViewCreated: (c) {
                                    _controller = c;
                                    _startPositionPolling();
                                  },
                                  onLoadStop: (c, _) async {
                                    if (_positionSeconds > 1.0) {
                                      await _seekTo(_positionSeconds);
                                    }
                                  },
                                  onRenderProcessGone: (c, _) async {
                                    await _recoverFromRendererCrash();
                                  },
                                ),
                              ),
                              if (_isRotatedFullscreen)
                                Positioned(
                                  top: 10,
                                  right: 12,
                                  child: SafeArea(
                                    child: IconButton.filledTonal(
                                      style: IconButton.styleFrom(
                                        backgroundColor: Colors.black54,
                                        foregroundColor: Colors.white,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Exit rotated fullscreen',
                                      icon: const Icon(Icons.screen_rotation_rounded, size: 18),
                                      onPressed: _toggleRotateFullscreen,
                                    ),
                                  ),
                                ),
                            ],
                          ),
              ),
            ),
            if (!_isRotatedFullscreen)
              Container(
                color: const Color(0xFF14151A),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    height: 38,
                    child: Row(
                      children: [
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Back 10s',
                          icon: const Icon(Icons.replay_10, color: Colors.white, size: 18),
                          onPressed: () => _seekTo(_positionSeconds - 10),
                        ),
                        if (_durationSeconds > 0) ...[
                          Text(
                            _formatTime(_positionSeconds),
                            style: const TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 2.5,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                              ),
                              child: Slider(
                                value: _positionSeconds.clamp(0.0, _durationSeconds).toDouble(),
                                max: _durationSeconds,
                                onChanged: (v) => setState(() => _positionSeconds = v),
                                onChangeEnd: _seekTo,
                              ),
                            ),
                          ),
                          Text(
                            _formatTime(_durationSeconds),
                            style: const TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                        ] else
                          const Spacer(),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Forward 10s',
                          icon: const Icon(Icons.forward_10, color: Colors.white, size: 18),
                          onPressed: () => _seekTo(_positionSeconds + 10),
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Rotate fullscreen',
                          icon: const Icon(Icons.screen_rotation_rounded, color: Colors.white, size: 17),
                          onPressed: _toggleRotateFullscreen,
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Share / Folder',
                          icon: const Icon(Icons.share_rounded, color: Colors.white70, size: 17),
                          onPressed: () async {
                            final msg = await widget.downloadManager.shareOrReveal(task);
                            if (!context.mounted || msg == null) return;
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                          },
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: task.savedToGallery ? 'Saved to Gallery' : 'Save to Gallery',
                          icon: Icon(
                            task.savedToGallery ? Icons.check_circle_rounded : Icons.photo_library_outlined,
                            size: 17,
                            color: Colors.white70,
                          ),
                          onPressed: () async {
                            final err = await widget.downloadManager.saveToGallery(task);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(err ?? 'Saved to Gallery (Magic Browser)')),
                            );
                          },
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Convert',
                          icon: const Icon(Icons.tune_rounded, color: Colors.white70, size: 17),
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onConvertRequested();
                          },
                        ),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                          tooltip: 'Copy path',
                          icon: const Icon(Icons.copy_rounded, color: Colors.white70, size: 16),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: task.outputPath));
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('File path copied')),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
