import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';

/// Cross-platform built-in video player for downloaded files.
/// Serves the local file over a temporary loopback HTTP server with full
/// HTTP Range (206 Partial Content) support so seeking works smoothly across
/// Android, iOS, Windows, macOS, and Linux without extra native plugins.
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
  bool _isLandscape = false;
  bool _isRotating = false;
  bool _isDisposed = false;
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

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (_isDisposed || !mounted) return;
    // Track actual device orientation safely without fighting WebView fullscreen.
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) return;
    final sz = view.physicalSize;
    final nowLandscape = sz.width > sz.height;
    if (nowLandscape != _isLandscape) {
      _isLandscape = nowLandscape;
      if (mounted) setState(() {});
    }
  }

  Future<void> _applyOrientation({required bool landscape}) async {
    if (_isDisposed || _isRotating) return;
    _isRotating = true;
    _isLandscape = landscape;
    try {
      if (Platform.isAndroid || Platform.isIOS) {
        if (landscape) {
          await SystemChrome.setEnabledSystemUIMode(
            SystemUiMode.immersiveSticky,
          );
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        } else {
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
          ]);
        }
      }
    } catch (_) {
      // Ignore transient platform orientation failures.
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      _isRotating = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleRotation() async {
    await _applyOrientation(landscape: !_isLandscape);
  }

  Future<void> _restoreOrientations() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([]);
    } catch (_) {}
  }

  Future<void> _autoRotateForVideo() async {
    try {
      final res = await _controller?.evaluateJavascript(
        source: '''
(function() {
  var v = document.querySelector('video');
  if (!v) return null;
  return { w: v.videoWidth || 0, h: v.videoHeight || 0 };
})();
''',
      );
      if (res is Map) {
        final w = (res['w'] as num?)?.toDouble() ?? 0;
        final h = (res['h'] as num?)?.toDouble() ?? 0;
        if (w > 0 && h > 0) {
          final isWide = (w / h) >= 1.15;
          await _applyOrientation(landscape: isWide);
          return;
        }
      }
    } catch (_) {}
    final vw = (widget.task.video.width ?? 0).toDouble();
    final vh = (widget.task.video.height ?? 0).toDouble();
    if (vw > 0 && vh > 0) {
      await _applyOrientation(landscape: (vw / vh) >= 1.15);
    }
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
              final rangeHeader =
                  request.headers.value(HttpHeaders.rangeHeader);
              request.response.headers.set(HttpHeaders.contentTypeHeader, mime);
              request.response.headers
                  .set(HttpHeaders.acceptRangesHeader, 'bytes');
              request.response.headers
                  .set(HttpHeaders.cacheControlHeader, 'no-store');

              if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
                final parts = rangeHeader.substring(6).split('-');
                final start = (int.tryParse(parts[0]) ?? 0)
                    .clamp(0, fileLength > 0 ? fileLength - 1 : 0);
                final end = (parts.length > 1 && parts[1].isNotEmpty)
                    ? (int.tryParse(parts[1]) ?? fileLength - 1)
                    : fileLength - 1;
                final safeEnd = end.clamp(start, fileLength - 1);
                final chunkLen = (safeEnd - start) + 1;

                request.response.statusCode = HttpStatus.partialContent;
                request.response.headers.set(
                  HttpHeaders.contentRangeHeader,
                  'bytes $start-$safeEnd/$fileLength',
                );
                request.response.headers.contentLength = chunkLen;
                await request.response
                    .addStream(file.openRead(start, safeEnd + 1))
                    .catchError((_) {});
              } else {
                request.response.statusCode = HttpStatus.ok;
                request.response.headers.contentLength = fileLength;
                await request.response
                    .addStream(file.openRead())
                    .catchError((_) {});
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
</body>
</html>
''');
            }
            await request.response.close().catchError((_) {});
          } catch (_) {
            try {
              await request.response.close();
            } catch (_) {}
          }
        },
        onError: (_) {},
      );

      if (!mounted) return;
      setState(() {
        _playerUrl = 'http://127.0.0.1:${server.port}/';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not start player: $e');
    }
  }

  void _startPositionPolling() {
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 600), (_) async {
      if (_isDisposed || !mounted || _isRotating || _controller == null) return;
      try {
        final result = await _controller?.evaluateJavascript(
          source:
              '(() => { const v = document.getElementById("player"); return v ? {t: v.currentTime || 0, d: isFinite(v.duration) ? v.duration : 0} : null; })()',
        );
        if (!mounted || _isDisposed || result is! Map) return;
        final t = (result['t'] as num?)?.toDouble() ?? 0;
        final d = (result['d'] as num?)?.toDouble() ?? 0;
        if ((t - _positionSeconds).abs() >= 0.4 ||
            (d - _durationSeconds).abs() >= 0.5) {
          setState(() {
            _positionSeconds = t;
            _durationSeconds = d;
          });
        }
      } catch (_) {
        // Safe no-op during surface recreation / orientation change.
      }
    });
  }

  Future<void> _seekTo(double seconds) async {
    final target = _durationSeconds > 0
        ? seconds.clamp(0.0, _durationSeconds)
        : seconds.clamp(0.0, double.infinity);
    setState(() => _positionSeconds = target.toDouble());
    try {
      await _controller?.evaluateJavascript(
        source:
            'const v = document.getElementById("player"); if (v) v.currentTime = ${target.toDouble()};',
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

  Future<void> _setSpeed(double rate) async {
    setState(() => _playbackRate = rate);
    try {
      await _controller?.evaluateJavascript(
        source:
            'const v = document.getElementById("player"); if (v) v.playbackRate = $rate;',
      );
    } catch (_) {}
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
    _restoreOrientations();
    _server?.close(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      appBar: _isLandscape
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF111216),
              foregroundColor: Colors.white,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.displayLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${task.sizeSummary} • ${task.video.typeBadge}',
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Rotate to Landscape',
                  icon: const Icon(Icons.screen_rotation_rounded),
                  onPressed: _toggleRotation,
                ),
                PopupMenuButton<double>(
                  tooltip: 'Playback speed',
                  initialValue: _playbackRate,
                  onSelected: _setSpeed,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 0.5, child: Text('0.5×')),
                    PopupMenuItem(value: 0.75, child: Text('0.75×')),
                    PopupMenuItem(value: 1.0, child: Text('1.0× (Normal)')),
                    PopupMenuItem(value: 1.25, child: Text('1.25×')),
                    PopupMenuItem(value: 1.5, child: Text('1.5×')),
                    PopupMenuItem(value: 2.0, child: Text('2.0×')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        '${_playbackRate}×',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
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
                                initialUrlRequest:
                                    URLRequest(url: WebUri(_playerUrl!)),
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
                                onEnterFullscreen: (c) async {
                                  await _autoRotateForVideo();
                                },
                                onExitFullscreen: (c) async {
                                  await _applyOrientation(landscape: false);
                                },
                              ),
                            ),
                            if (_isLandscape)
                              Positioned(
                                top: 10,
                                right: 12,
                                child: SafeArea(
                                  child: Material(
                                    color: Colors.black54,
                                    shape: const CircleBorder(),
                                    child: IconButton(
                                      tooltip: 'Rotate to Portrait',
                                      icon: const Icon(
                                        Icons.stay_current_portrait_rounded,
                                        color: Colors.white,
                                      ),
                                      onPressed: _toggleRotation,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
            ),
          ),
          if (!_isLandscape)
            Container(
              color: const Color(0xFF14151A),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Saved: ${task.outputPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                    if (_durationSeconds > 0) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          IconButton(
                            tooltip: 'Back 10 seconds',
                            icon: const Icon(
                              Icons.replay_10,
                              color: Colors.white,
                              size: 26,
                            ),
                            onPressed: () => _seekTo(_positionSeconds - 10),
                          ),
                          Text(
                            _formatTime(_positionSeconds),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              value: _positionSeconds
                                  .clamp(0.0, _durationSeconds)
                                  .toDouble(),
                              max: _durationSeconds,
                              onChanged: (v) =>
                                  setState(() => _positionSeconds = v),
                              onChangeEnd: _seekTo,
                            ),
                          ),
                          Text(
                            _formatTime(_durationSeconds),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Forward 10 seconds',
                            icon: const Icon(
                              Icons.forward_10,
                              color: Colors.white,
                              size: 26,
                            ),
                            onPressed: () => _seekTo(_positionSeconds + 10),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final msg = await widget.downloadManager
                                .shareOrReveal(task);
                            if (!context.mounted || msg == null) return;
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text(msg)));
                          },
                          icon: const Icon(Icons.share, size: 18),
                          label: const Text('Share / Folder'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final err = await widget.downloadManager
                                .saveToGallery(task);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  err ?? 'Saved to Gallery (Magic Browser)',
                                ),
                              ),
                            );
                          },
                          icon: Icon(task.savedToGallery ? Icons.check_circle : Icons.photo_library_outlined, size: 18, color: Colors.white),
                          label: Text(task.savedToGallery ? 'Saved' : 'Gallery', style: const TextStyle(color: Colors.white)),
                        ),
                        OutlinedButton.icon(
                          onPressed: () { Navigator.pop(context); widget.onConvertRequested(); },
                          icon: const Icon(Icons.high_quality_outlined, size: 18, color: Colors.white),
                          label: const Text('Convert', style: TextStyle(color: Colors.white)),
                        ),
                        IconButton(
                          tooltip: 'Copy file path',
                          icon: const Icon(Icons.copy_rounded, size: 18, color: Colors.white70),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: task.outputPath),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('File path copied')),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
