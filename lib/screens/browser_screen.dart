import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../config/app_meta.dart';
import '../models/video_models.dart';
import '../services/ad_blocker_service.dart';
import '../services/background_media_js.dart';
import '../services/background_media_service.dart';
import '../services/context_menu_js.dart';
import '../services/browser_settings_service.dart';
import '../services/browser_storage_service.dart';
import '../services/download_manager.dart';
import '../services/pip_service.dart';
import '../services/video_sniffer_js.dart';
import '../services/vpn_service.dart';
import 'history_cache_screen.dart';
import 'new_tab_page.dart';

part 'browser/browser_navigation.dart';
part 'browser/browser_menus.dart';
part 'browser/browser_sheets.dart';
part 'browser/browser_downloads_preview.dart';
part 'browser/browser_downloads_sheet.dart';
part 'browser/browser_chrome_desktop.dart';
part 'browser/browser_chrome_mobile.dart';
part 'browser/browser_webview.dart';

const String kNewTabUrl = 'magic://newtab';

class BrowserTabModel {
  final String id;
  final bool isIncognito;
  String url;
  String title;
  double progress;
  int blockedAds;
  bool readerMode;
  bool nightMode;
  bool hasLoadedWebView;
  String? loadError;
  bool isVideoPlaying;
  int? playingVideoWidth;
  int? playingVideoHeight;
  InAppWebViewController? controller;
  final Map<String, DetectedVideo> detectedVideos = {};
  bool hasDrmProtectedVideo = false;
  String? drmVideoTitle;

  BrowserTabModel({
    required this.id,
    required this.isIncognito,
    required this.url,
    this.title = 'New tab',
    this.progress = 1.0,
    this.blockedAds = 0,
    this.readerMode = false,
    this.nightMode = false,
    this.hasLoadedWebView = false,
    this.isVideoPlaying = false,
    this.playingVideoWidth,
    this.playingVideoHeight,
  });

  bool get isNewTab => url == kNewTabUrl || url.isEmpty;

  void clearDetected() {
    detectedVideos.clear();
    hasDrmProtectedVideo = false;
    drmVideoTitle = null;
  }
}

class BrowserScreen extends StatefulWidget {
  final DownloadManager downloadManager;
  final BrowserSettingsService settings;
  final VpnService? vpnService;
  final VoidCallback onOpenDownloadsTab;
  final VoidCallback onOpenConverterTab;
  final VoidCallback onOpenSettingsTab;
  final VoidCallback? onOpenVpnTab;

  const BrowserScreen({
    super.key,
    required this.downloadManager,
    required this.settings,
    this.vpnService,
    required this.onOpenDownloadsTab,
    required this.onOpenConverterTab,
    required this.onOpenSettingsTab,
    this.onOpenVpnTab,
  });

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen>
    with WidgetsBindingObserver {
  final BrowserStorageService _storage = BrowserStorageService();
  final TextEditingController _urlController = TextEditingController();
  final Dio _probeDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      followRedirects: true,
      maxRedirects: 5,
    ),
  );
  final TextEditingController _findController = TextEditingController();

  final List<BrowserTabModel> _tabs = [];
  int _activeTabIndex = 0;

  List<BookmarkItem> _bookmarks = [];
  List<BookmarkItem> _history = [];
  bool _desktopMode = false;
  bool _showFindBar = false;
  bool _isContextMenuOpen = false;
  DateTime? _lastContextMenuAt;
  bool _isInPipMode = false;
  double? _fabLeft;
  double? _fabTop;
  int _findMatches = 0;
  int _findActiveMatch = 0;

  PullToRefreshController? _pullToRefreshController;

  BrowserTabModel get _activeTab => _tabs[_activeTabIndex];

  int get _totalBlockedAds =>
      _tabs.fold<int>(0, (sum, t) => sum + t.blockedAds);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _desktopMode = widget.settings.desktopModeDefault;
    if (AppMeta.isMobilePlatform) {
      try {
        _pullToRefreshController = PullToRefreshController(
          onRefresh: () async {
            await _activeTab.controller?.reload();
          },
        );
      } catch (_) {}
    }
    _tabs.add(
      BrowserTabModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        isIncognito: false,
        url: kNewTabUrl,
        title: 'New tab',
      ),
    );
    _activeTabIndex = 0;
    _loadSavedData();
    widget.settings.addListener(_onSettingsChanged);
    BackgroundMediaService.listenToRemoteActions((action) {
      final ctrl = _activeTab.controller;
      if (ctrl == null) return;
      if (action == 'play') {
        ctrl.evaluateJavascript(source: 'const m = document.querySelector("video,audio"); if (m) m.play().catch(()=>{});');
      } else if (action == 'pause') {
        ctrl.evaluateJavascript(source: 'if (window.__vbForcePauseMedia) window.__vbForcePauseMedia(); else document.querySelectorAll("video,audio").forEach(m => m.pause());');
      } else if (action == 'stop') {
        ctrl.evaluateJavascript(source: 'if (window.__vbForcePauseMedia) window.__vbForcePauseMedia(); else document.querySelectorAll("video,audio").forEach(m => m.pause());');
        BackgroundMediaService.stop();
      _activeTab.controller?.evaluateJavascript(
        source: 'window.__vbIsAppBackgrounded = false;',
      );
      }
    });
    PipService.listenToPipChanges((inPip) async {
      if (!mounted) return;
      setState(() => _isInPipMode = inPip);
      if (!inPip) {
        await _activeTab.controller?.evaluateJavascript(
          source: 'if (window.__vidBrowserExitVideoPip) window.__vidBrowserExitVideoPip();',
        );
      }
    });
  }

  Future<bool> _enterVideoPipForActiveTab() async {
    if (!AppMeta.isAndroid || !_activeTab.isVideoPlaying) return false;
    int? vw;
    int? vh;
    try {
      final result = await _activeTab.controller?.evaluateJavascript(
        source:
            'window.__vidBrowserEnterVideoPip ? window.__vidBrowserEnterVideoPip() : null;',
      );
      if (result is! Map) {
        // No actively playing video frame found -> do NOT enter PiP on normal webpages
        return false;
      }
      vw = (result['width'] as num?)?.toInt();
      vh = (result['height'] as num?)?.toInt();
    } catch (_) {
      return false;
    }

    vw ??= _activeTab.playingVideoWidth ?? 16;
    vh ??= _activeTab.playingVideoHeight ?? 9;

    if (mounted) setState(() => _isInPipMode = true);
    final ok = await PipService.enterNativePip(
      videoWidth: vw,
      videoHeight: vh,
    );
    if (!ok && mounted) {
      setState(() => _isInPipMode = false);
      await _activeTab.controller?.evaluateJavascript(
        source: 'if (window.__vidBrowserExitVideoPip) window.__vidBrowserExitVideoPip();',
      );
    }
    return ok;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _persistNormalTabs();
      if (widget.settings.backgroundPlayEnabled) {
        _activeTab.controller?.evaluateJavascript(
          source:
              'if (window.__vbResumeBackgroundMedia) window.__vbResumeBackgroundMedia();',
        );
        if (_activeTab.isVideoPlaying) {
          final host = Uri.tryParse(_activeTab.url)?.host ?? 'Magic Browser';
          BackgroundMediaService.start(
            title: _activeTab.title.isEmpty ? host : _activeTab.title,
            subtitle: host,
            isPlaying: true,
          );
        }
      }
    }
    if (state == AppLifecycleState.inactive &&
        widget.settings.autoPipOnMinimize &&
        _activeTab.isVideoPlaying &&
        !_isInPipMode) {
      _enterVideoPipForActiveTab();
    } else if (state == AppLifecycleState.resumed) {
      BackgroundMediaService.stop();
      _activeTab.controller?.evaluateJavascript(
        source: 'window.__vbIsAppBackgrounded = false;',
      );
      if (_isInPipMode) {
        if (mounted) setState(() => _isInPipMode = false);
        _activeTab.controller?.evaluateJavascript(
          source: 'if (window.__vidBrowserExitVideoPip) window.__vidBrowserExitVideoPip();',
        );
      }
    }
  }


  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    _urlController.dispose();
    _findController.dispose();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    final tab = _activeTab;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 760;

        final detectedCount = tab.isNewTab ? 0 : tab.detectedVideos.length;

        return Scaffold(
          body: Column(
            children: [
              if (!_isInPipMode)
                (isDesktop
                    ? _buildDesktopChrome(context, tab)
                    : _buildMobileTopBar(context, tab)),
              if (_showFindBar)
                Material(
                  elevation: 2,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _findController,
                            autofocus: true,
                            decoration: InputDecoration(
                              hintText: 'Find in page...',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              border: const OutlineInputBorder(),
                              suffixText: _findMatches > 0
                                  ? '$_findActiveMatch/$_findMatches'
                                  : null,
                            ),
                            onChanged: (val) => tab.controller?.findAllAsync(
                              find: val,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.keyboard_arrow_up),
                          onPressed: () =>
                              tab.controller?.findNext(forward: false),
                        ),
                        IconButton(
                          icon: const Icon(Icons.keyboard_arrow_down),
                          onPressed: () =>
                              tab.controller?.findNext(forward: true),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            tab.controller?.clearMatches();
                            _findController.clear();
                            setState(() {
                              _showFindBar = false;
                              _findMatches = 0;
                              _findActiveMatch = 0;
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, vp) {
                    const double btnSize = 52;
                    const double pad = 12;
                    final safePad = MediaQuery.paddingOf(ctx);
                    final minX = safePad.left + pad;
                    final maxX = (vp.maxWidth - safePad.right - btnSize - pad)
                        .clamp(minX, double.infinity);
                    final minY = pad;
                    final maxY = (vp.maxHeight -
                            (isDesktop ? safePad.bottom : 0) -
                            btnSize -
                            pad)
                        .clamp(minY, double.infinity);
                    final left = (_fabLeft ?? maxX).clamp(minX, maxX);
                    final top = (_fabTop ?? maxY).clamp(minY, maxY);

                    return Stack(
                      children: [
                        Positioned.fill(
                          child: IndexedStack(
                            index: _activeTabIndex,
                            children: _tabs
                                .map((t) => _buildTabContent(t, isDesktop))
                                .toList(),
                          ),
                        ),
                        if (detectedCount > 0 && !_isInPipMode)
                          Positioned(
                            left: left,
                            top: top,
                            child: GestureDetector(
                              onPanUpdate: (details) {
                                setState(() {
                                  _fabLeft =
                                      ((_fabLeft ?? maxX) + details.delta.dx)
                                          .clamp(minX, maxX);
                                  _fabTop =
                                      ((_fabTop ?? maxY) + details.delta.dy)
                                          .clamp(minY, maxY);
                                });
                              },
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Material(
                                    color: const Color(0xFFFF3B30),
                                    shape: const CircleBorder(),
                                    elevation: 6,
                                    shadowColor: Colors.black54,
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: _showDetectedVideosSheet,
                                      child: const SizedBox(
                                        width: btnSize,
                                        height: btnSize,
                                        child: Icon(
                                          Icons.download_rounded,
                                          color: Colors.white,
                                          size: 28,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (detectedCount > 1)
                                    Positioned(
                                      right: -2,
                                      top: -2,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black87,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: Text(
                                          '$detectedCount',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              if (!_isInPipMode) _buildBackgroundDownloadBar(),
              if (!isDesktop && !_isInPipMode) _buildMobileBottomBar(context, tab),
            ],
          ),
        );
      },
    );
  }

  /// Library-private state rebuild bridge for extension methods in part files.
  void _rebuild(VoidCallback fn) => setState(fn);
}
