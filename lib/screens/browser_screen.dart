import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../config/app_meta.dart';
import '../models/video_models.dart';
import '../services/ad_blocker_service.dart';
import '../services/background_media_js.dart';
import '../services/context_menu_js.dart';
import '../services/browser_settings_service.dart';
import '../services/browser_storage_service.dart';
import '../services/download_manager.dart';
import '../services/pip_service.dart';
import '../services/video_sniffer_js.dart';
import '../services/vpn_service.dart';
import 'history_cache_screen.dart';
import 'new_tab_page.dart';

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
      }
    }
    if (state == AppLifecycleState.inactive &&
        widget.settings.autoPipOnMinimize &&
        _activeTab.isVideoPlaying &&
        !_isInPipMode) {
      _enterVideoPipForActiveTab();
    } else if (state == AppLifecycleState.resumed && _isInPipMode) {
      if (mounted) setState(() => _isInPipMode = false);
      _activeTab.controller?.evaluateJavascript(
        source: 'if (window.__vidBrowserExitVideoPip) window.__vidBrowserExitVideoPip();',
      );
    }
  }

  void _onSettingsChanged() {
    _applySettingsToActiveTab();
    if (mounted) setState(() {});
  }

  Future<void> _applySettingsToActiveTab() async {
    final s = widget.settings;
    await _activeTab.controller?.setSettings(
      settings: _buildWebViewSettings(
        isIncognito: _activeTab.isIncognito,
        settings: s,
      ),
    );
    await _activeTab.controller?.evaluateJavascript(
      source: 'window.__vbAllowBackgroundPlay = ${s.backgroundPlayEnabled};',
    );
  }

  InAppWebViewSettings _buildWebViewSettings({
    required bool isIncognito,
    required BrowserSettingsService settings,
  }) {
    return InAppWebViewSettings(
      javaScriptEnabled: settings.javascriptEnabled,
      mediaPlaybackRequiresUserGesture: false,
      allowsInlineMediaPlayback: true,
      allowsPictureInPictureMediaPlayback: true,
      useHybridComposition: AppMeta.isAndroid,
      incognito: isIncognito,
      cacheEnabled: !isIncognito,
      clearCache: isIncognito,
      cacheMode:
          isIncognito ? CacheMode.LOAD_NO_CACHE : CacheMode.LOAD_DEFAULT,
      domStorageEnabled: !isIncognito,
      databaseEnabled: !isIncognito,
      thirdPartyCookiesEnabled: !isIncognito,
      saveFormData: !isIncognito,
      userAgent:
          _desktopMode ? AppMeta.userAgentDesktop : AppMeta.userAgentMobile,
      preferredContentMode: _desktopMode
          ? UserPreferredContentMode.DESKTOP
          : UserPreferredContentMode.MOBILE,
      useShouldInterceptRequest: AppMeta.isAndroid,
      javaScriptCanOpenWindowsAutomatically: !settings.blockPopups,
      supportMultipleWindows: true,
      contentBlockers:
          settings.adBlockEnabled ? AdBlockerService.buildContentBlockers() : [],
    );
  }

  void _syncUrlController(BrowserTabModel tab) {
    _urlController.text = tab.isNewTab ? '' : tab.url;
  }

  Future<void> _persistNormalTabs() async {
    final normalTabs = <SavedTabItem>[];
    int activeNormalIndex = 0;
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      if (t.isIncognito) continue;
      if (i == _activeTabIndex) {
        activeNormalIndex = normalTabs.length;
      }
      normalTabs.add(
        SavedTabItem(
          id: t.id,
          url: t.url,
          title: t.title,
        ),
      );
    }
    if (normalTabs.isEmpty) {
      await _storage.saveOpenTabs(
        [
          SavedTabItem(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            url: kNewTabUrl,
            title: 'New tab',
          ),
        ],
        0,
      );
      return;
    }
    await _storage.saveOpenTabs(
      normalTabs,
      activeNormalIndex.clamp(0, normalTabs.length - 1),
    );
  }

  Future<void> _wipePrivateTabData(BrowserTabModel tab) async {
    if (!tab.isIncognito) return;
    tab.clearDetected();
    tab.isVideoPlaying = false;
    tab.playingVideoWidth = null;
    tab.playingVideoHeight = null;
    try {
      await tab.controller?.evaluateJavascript(
        source:
            'try { localStorage.clear(); sessionStorage.clear(); } catch (e) {}',
      );
    } catch (_) {}
  }

  void _createNewTab({
    required bool isIncognito,
    String initialUrl = kNewTabUrl,
  }) {
    final isWeb = initialUrl != kNewTabUrl;
    final tab = BrowserTabModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      isIncognito: isIncognito,
      url: initialUrl,
      title: isIncognito ? 'Private tab' : 'New tab',
      progress: isWeb ? 0.1 : 1.0,
      nightMode: widget.settings.nightModeWebDefault,
      hasLoadedWebView: isWeb,
    );
    setState(() {
      _tabs.add(tab);
      _activeTabIndex = _tabs.length - 1;
      _syncUrlController(tab);
    });
    if (!isIncognito) {
      _persistNormalTabs();
    }
  }

  void _closeTab(int index) {
    final closing = _tabs[index];
    if (closing.isIncognito) {
      _wipePrivateTabData(closing);
    }
    if (_tabs.length == 1) {
      final replacement = BrowserTabModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        isIncognito: false,
        url: kNewTabUrl,
        title: 'New tab',
      );
      setState(() {
        _tabs[0] = replacement;
        _activeTabIndex = 0;
        _syncUrlController(replacement);
      });
      _persistNormalTabs();
      return;
    }
    setState(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      }
      _syncUrlController(_activeTab);
    });
    _persistNormalTabs();
  }

  void _selectTab(int index) {
    setState(() {
      _activeTabIndex = index;
      _syncUrlController(_activeTab);
    });
    _persistNormalTabs();
  }

  Future<void> _loadSavedData() async {
    final bm = await _storage.loadBookmarks();
    final hi = await _storage.loadHistory();
    final session = await _storage.loadOpenTabs();
    if (!mounted) return;
    setState(() {
      _bookmarks = bm;
      _history = hi;
      if (session != null && session.tabs.isNotEmpty) {
        _tabs
          ..clear()
          ..addAll(
            session.tabs.map((s) {
              final isWeb = s.url != kNewTabUrl && s.url.isNotEmpty;
              return BrowserTabModel(
                id: s.id,
                isIncognito: false,
                url: isWeb ? s.url : kNewTabUrl,
                title: s.title.isNotEmpty ? s.title : 'New tab',
                progress: isWeb ? 0.1 : 1.0,
                nightMode: widget.settings.nightModeWebDefault,
                hasLoadedWebView: isWeb,
              );
            }),
          );
        _activeTabIndex = session.activeIndex.clamp(0, _tabs.length - 1);
        _syncUrlController(_activeTab);
      }
    });
  }

  void _navigateToInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    if (trimmed == kNewTabUrl) {
      setState(() {
        _activeTab.url = kNewTabUrl;
        _activeTab.title = _activeTab.isIncognito ? 'Private tab' : 'New tab';
        _activeTab.progress = 1.0;
        _activeTab.clearDetected();
        _syncUrlController(_activeTab);
      });
      return;
    }

    Uri target;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final normalized =
          widget.settings.httpsOnly && trimmed.startsWith('http://')
              ? trimmed.replaceFirst('http://', 'https://')
              : trimmed;
      target = Uri.parse(normalized);
    } else if (!trimmed.contains(' ') && trimmed.contains('.')) {
      target = Uri.parse('https://$trimmed');
    } else {
      target = Uri.parse(
        '${widget.settings.searchEngine.queryPrefix}${Uri.encodeQueryComponent(trimmed)}',
      );
    }

    final urlStr = target.toString();
    final tab = _activeTab;
    setState(() {
      tab.url = urlStr;
      tab.progress = 0.1;
      tab.loadError = null;
      tab.clearDetected();
      tab.hasLoadedWebView = true;
      _urlController.text = urlStr;
    });

    tab.controller?.loadUrl(
      urlRequest: URLRequest(
        url: WebUri.uri(target),
        headers: widget.settings.sendDoNotTrack ? const {'DNT': '1'} : null,
      ),
    );
    FocusScope.of(context).unfocus();
  }

  Future<void> _triggerPipMode() async {
    if (!_activeTab.isVideoPlaying) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Play a video first to enable Picture-in-Picture'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final nativeEntered = await _enterVideoPipForActiveTab();
    if (nativeEntered) return;

    final res = await _activeTab.controller?.evaluateJavascript(
      source: BackgroundMediaJs.triggerVideoPipScript,
    );
    if (!mounted) return;
    final msg = res?.toString() == 'ENTERED_PIP'
        ? 'Picture-in-Picture enabled'
        : res?.toString() == 'EXITED_PIP'
            ? 'Exited Picture-in-Picture'
            : 'Play a video first to use Picture-in-Picture';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _toggleReaderMode() async {
    final res = await _activeTab.controller?.evaluateJavascript(
      source: BackgroundMediaJs.toggleReaderModeScript,
    );
    setState(() => _activeTab.readerMode = res?.toString() == 'ON');
  }

  Future<void> _toggleNightMode() async {
    final res = await _activeTab.controller?.evaluateJavascript(
      source: BackgroundMediaJs.toggleNightModeScript,
    );
    setState(() => _activeTab.nightMode = res?.toString() == 'ON');
  }

  Future<void> _recordHistory(
    BrowserTabModel tab,
    String title,
    String url,
  ) async {
    if (tab.isIncognito ||
        url.isEmpty ||
        url == 'about:blank' ||
        url == kNewTabUrl) {
      return;
    }
    _history.removeWhere((h) => h.url == url);
    _history.insert(0, BookmarkItem(title: title, url: url));
    if (_history.length > 100) {
      _history = _history.sublist(0, 100);
    }
    await _storage.saveHistory(_history);
  }

  Future<void> _toggleBookmark() async {
    final currentUrl = _activeTab.url;
    if (currentUrl == kNewTabUrl) return;
    final existingIdx = _bookmarks.indexWhere((b) => b.url == currentUrl);
    setState(() {
      if (existingIdx >= 0) {
        _bookmarks.removeAt(existingIdx);
      } else {
        _bookmarks.insert(
          0,
          BookmarkItem(title: _activeTab.title, url: currentUrl),
        );
      }
    });
    await _storage.saveBookmarks(_bookmarks);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          existingIdx >= 0 ? 'Bookmark removed' : 'Added to bookmarks',
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _showAddShortcutDialog() {
    final titleCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add site shortcut'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. YouTube',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'URL',
                hintText: 'https://www.youtube.com',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final rawUrl = urlCtrl.text.trim();
              if (rawUrl.isEmpty) return;
              final finalUrl = rawUrl.startsWith('http')
                  ? rawUrl
                  : 'https://$rawUrl';
              final title = titleCtrl.text.trim().isEmpty
                  ? finalUrl.replaceFirst(RegExp(r'^https?://'), '')
                  : titleCtrl.text.trim();
              setState(() {
                _bookmarks.removeWhere((b) => b.url == finalUrl);
                _bookmarks.insert(0, BookmarkItem(title: title, url: finalUrl));
              });
              await _storage.saveBookmarks(_bookmarks);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Future<void> _registerDetectedVideo(
    BrowserTabModel tab,
    Map<dynamic, dynamic> data,
  ) async {
    final url = data['url']?.toString() ?? '';
    if (url.isEmpty) return;

    final incomingW = (data['width'] as num?)?.toInt();
    final incomingH = (data['height'] as num?)?.toInt();
    final existing = tab.detectedVideos[url];
    if (existing != null) {
      final needsSizeUpdate = (incomingW != null && incomingW > 0) &&
          (existing.width == null || existing.width == 0);
      if (!needsSizeUpdate) return;
    }

    final streamTypeRaw = data['streamType']?.toString() ?? 'direct';
    final StreamType streamType = streamTypeRaw == 'hls'
        ? StreamType.hls
        : (streamTypeRaw == 'dash' ? StreamType.dash : StreamType.direct);

    final cookieMap = <String, String>{};
    try {
      final videoCookies =
          await CookieManager.instance().getCookies(url: WebUri(url));
      for (final c in videoCookies) {
        cookieMap[c.name] = c.value;
      }
      if (tab.url.startsWith('http')) {
        final pageCookies =
            await CookieManager.instance().getCookies(url: WebUri(tab.url));
        for (final c in pageCookies) {
          cookieMap.putIfAbsent(c.name, () => c.value);
        }
      }
    } catch (_) {}
    final cookieHeader =
        cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');

    String origin = '';
    try {
      final pageUri = Uri.parse(tab.url);
      if (pageUri.hasScheme && pageUri.host.isNotEmpty) {
        origin = '${pageUri.scheme}://${pageUri.host}';
      }
    } catch (_) {}

    final headers = <String, String>{
      'User-Agent':
          _desktopMode ? AppMeta.userAgentDesktop : AppMeta.userAgentMobile,
      if (tab.url.startsWith('http')) 'Referer': tab.url,
      if (origin.isNotEmpty) 'Origin': origin,
      if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
    };

    final video = DetectedVideo(
      url: url,
      title: (data['title']?.toString().trim().isNotEmpty == true)
          ? data['title'].toString().trim()
          : tab.title,
      pageUrl: data['pageUrl']?.toString() ?? tab.url,
      streamType: streamType,
      mimeType: data['mimeType']?.toString() ?? 'video/mp4',
      width: (data['width'] as num?)?.toInt(),
      height: (data['height'] as num?)?.toInt(),
      durationSeconds: (data['duration'] as num?)?.toDouble(),
      posterUrl: data['poster']?.toString(),
      contentLength: data['contentLength']?.toString(),
      headers: headers,
      isDrmProtected: data['isDrm'] == true,
    );

    if (!mounted) return;
    setState(() {
      tab.detectedVideos[url] = video;
    });
  }

  void _showBrowserMenu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Quick icon strip like real Brave/Chrome menu
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _MenuQuickIcon(
                      icon: Icons.add_box_outlined,
                      label: 'New tab',
                      onTap: () {
                        Navigator.pop(ctx);
                        _createNewTab(isIncognito: false);
                      },
                    ),
                    _MenuQuickIcon(
                      icon: Icons.privacy_tip_outlined,
                      label: 'Private',
                      onTap: () {
                        Navigator.pop(ctx);
                        _createNewTab(isIncognito: true);
                      },
                    ),
                    _MenuQuickIcon(
                      icon: Icons.download_rounded,
                      label: 'Downloads',
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onOpenDownloadsTab();
                      },
                    ),
                    _MenuQuickIcon(
                      icon: Icons.high_quality_rounded,
                      label: 'Converter',
                      onTap: () {
                        Navigator.pop(ctx);
                        widget.onOpenConverterTab();
                      },
                    ),
                  ],
                ),
                const Divider(height: 22),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.collections_bookmark_outlined),
                  title: const Text('Bookmarks & History'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showLibrarySheet();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.history_edu_outlined),
                  title: const Text('History & Cache Details'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => HistoryCacheScreen(
                          onOpenUrl: (url) => _navigateToInput(url),
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.video_library_outlined),
                  title: Text(
                    'Detected Videos (${_activeTab.detectedVideos.length})',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showDetectedVideosSheet();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.picture_in_picture_alt),
                  title: const Text('Picture-in-Picture (PiP)'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _triggerPipMode();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.search),
                  title: const Text('Find in page'),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _showFindBar = true);
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(
                    _activeTab.readerMode ? 'Exit Reader Mode' : 'Reader Mode',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _toggleReaderMode();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.dark_mode_outlined),
                  title: Text(
                    _activeTab.nightMode
                        ? 'Turn off Night Web'
                        : 'Night Web Mode',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _toggleNightMode();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: Icon(
                    _desktopMode ? Icons.smartphone : Icons.desktop_windows,
                  ),
                  title: Text(
                    _desktopMode ? 'Switch to Mobile Site' : 'Desktop Site',
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    setState(() => _desktopMode = !_desktopMode);
                    await _applySettingsToActiveTab();
                    await _activeTab.controller?.reload();
                  },
                ),
                ListTile(
                  dense: true,
                  leading: Icon(
                    Theme.of(context).brightness == Brightness.dark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                  ),
                  title: const Text('Toggle Day / Night Theme'),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.settings.toggleDayNight();
                  },
                ),
                const Divider(height: 12),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.settings_outlined),
                  title: const Text('Settings'),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onOpenSettingsTab();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showContextMenuSheet(
    BrowserTabModel tab,
    Map<dynamic, dynamic> data,
  ) async {
    final now = DateTime.now();
    if (_isContextMenuOpen) return;
    if (_lastContextMenuAt != null &&
        now.difference(_lastContextMenuAt!).inMilliseconds < 450) {
      return;
    }
    _isContextMenuOpen = true;
    _lastContextMenuAt = now;
    final kind = data['type']?.toString() ?? 'page';
    final href = data['href']?.toString() ?? '';
    final src = data['src']?.toString() ?? '';
    final targetUrl = href.isNotEmpty ? href : (src.isNotEmpty ? src : tab.url);
    final label = data['text']?.toString().trim() ?? '';
    final hasLinkOrMedia = href.isNotEmpty || src.isNotEmpty;

    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    final size = overlay?.size ?? MediaQuery.sizeOf(context);
    final rawX = (data['x'] as num?)?.toDouble();
    final rawY = (data['y'] as num?)?.toDouble();
    final dx = (rawX != null && rawX > 0)
        ? rawX.clamp(8.0, (size.width - 230).clamp(8.0, size.width))
        : (size.width / 2 - 110).clamp(8.0, size.width);
    final topOffset = AppMeta.isDesktopPlatform ? 96.0 : 68.0;
    final dy = (rawY != null && rawY > 0)
        ? (rawY + topOffset).clamp(topOffset, (size.height - 260).clamp(topOffset, size.height))
        : (size.height / 2 - 100).clamp(topOffset, size.height);

    final items = <PopupMenuEntry<String>>[
      if (hasLinkOrMedia) ...[
        const PopupMenuItem(
          value: 'new_tab',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.tab, size: 17),
              SizedBox(width: 10),
              Text('Open link in new tab', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'new_private_tab',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.privacy_tip_outlined, size: 17),
              SizedBox(width: 10),
              Text('Open link in private tab', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'new_window',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.open_in_new, size: 17),
              SizedBox(width: 10),
              Text('Open link in new window', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'copy_link',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.copy, size: 17),
              SizedBox(width: 10),
              Text('Copy link address', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ],
      if (kind == 'video' || (src.isNotEmpty && kind != 'image')) ...[
        if (hasLinkOrMedia) const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          value: 'download_video',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.download_rounded, size: 18, color: Color(0xFFFF3B30)),
              SizedBox(width: 10),
              Text('Download video', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
      ],
      if (hasLinkOrMedia) const PopupMenuDivider(height: 8),
      const PopupMenuItem(
        value: 'back',
        height: 36,
        child: Row(
          children: [
            Icon(Icons.arrow_back, size: 17),
            SizedBox(width: 10),
            Text('Back', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'forward',
        height: 36,
        child: Row(
          children: [
            Icon(Icons.arrow_forward, size: 17),
            SizedBox(width: 10),
            Text('Forward', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'reload',
        height: 36,
        child: Row(
          children: [
            Icon(Icons.refresh, size: 17),
            SizedBox(width: 10),
            Text('Reload', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
      if (!hasLinkOrMedia)
        const PopupMenuItem(
          value: 'copy_link',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.copy, size: 17),
              SizedBox(width: 10),
              Text('Copy page URL', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
    ];

    String? choice;
    try {
      choice = await showMenu<String>(
        context: context,
        position: RelativeRect.fromLTRB(dx, dy, size.width - dx, size.height - dy),
        elevation: 8,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        items: items,
      );
    } finally {
      _isContextMenuOpen = false;
      _lastContextMenuAt = DateTime.now();
    }

    if (choice == null || !mounted) return;
    switch (choice) {
      case 'new_tab':
        _createNewTab(isIncognito: tab.isIncognito, initialUrl: targetUrl);
        break;
      case 'new_private_tab':
        _createNewTab(isIncognito: true, initialUrl: targetUrl);
        break;
      case 'new_window':
        if (AppMeta.isDesktopPlatform) {
          try {
            await Process.start(
              Platform.resolvedExecutable,
              [],
              mode: ProcessStartMode.detached,
            );
            return;
          } catch (_) {}
        }
        _createNewTab(isIncognito: tab.isIncognito, initialUrl: targetUrl);
        break;
      case 'download_video':
        if (src.startsWith('http')) {
          final lower = src.toLowerCase();
          await _registerDetectedVideo(tab, {
            'url': src,
            'title': label.isNotEmpty ? label : tab.title,
            'pageUrl': tab.url,
            'streamType': lower.contains('.m3u8')
                ? 'hls'
                : (lower.contains('.mpd') ? 'dash' : 'direct'),
            'mimeType': lower.contains('.webm') ? 'video/webm' : 'video/mp4',
          });
        }
        if (mounted) _showDetectedVideosSheet();
        break;
      case 'copy_link':
        await Clipboard.setData(ClipboardData(text: targetUrl));
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Link copied'),
            duration: Duration(seconds: 2),
          ),
        );
        break;
      case 'back':
        await tab.controller?.goBack();
        break;
      case 'forward':
        await tab.controller?.goForward();
        break;
      case 'reload':
        await tab.controller?.reload();
        break;
    }
  }

  void _showShieldsPanel() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => AnimatedBuilder(
        animation: widget.settings,
        builder: (ctx, _) {
          final s = widget.settings;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.shield,
                      color: s.adBlockEnabled
                          ? const Color(0xFFFF5500)
                          : Colors.grey,
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Magic Shields',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                          Text(
                            '${_activeTab.blockedAds} ads & trackers blocked on this tab',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ads & Trackers Blocking'),
                  value: s.adBlockEnabled,
                  onChanged: (v) async {
                    await s.setAdBlockEnabled(v);
                    await _activeTab.controller?.reload();
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Background Video & Audio Play'),
                  value: s.backgroundPlayEnabled,
                  onChanged: (v) async => s.setBackgroundPlayEnabled(v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Block Popups'),
                  value: s.blockPopups,
                  onChanged: (v) async => s.setBlockPopups(v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('HTTPS-Only Upgrade'),
                  value: s.httpsOnly,
                  onChanged: (v) async => s.setHttpsOnly(v),
                ),
                if (widget.vpnService != null)
                  AnimatedBuilder(
                    animation: widget.vpnService!,
                    builder: (ctx, _) {
                      final vpn = widget.vpnService!;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.vpn_lock,
                          color: vpn.isConnected ? Colors.green : Colors.grey,
                        ),
                        title: Text(
                          vpn.isConnected
                              ? 'Magic VPN: On (${vpn.activeScope.label})'
                              : 'Magic VPN: Off',
                        ),
                        subtitle: Text(
                          '${vpn.activeProtocol.label} • Tap to configure',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: Switch(
                          value: vpn.isConnected,
                          onChanged: vpn.isBusy
                              ? null
                              : (_) async {
                                  if (vpn.isConnected) {
                                    await vpn.disconnect();
                                  } else if (vpn.hasValidConfiguration) {
                                    await vpn.connect();
                                  } else {
                                    Navigator.pop(ctx);
                                    widget.onOpenVpnTab?.call();
                                  }
                                },
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          widget.onOpenVpnTab?.call();
                        },
                      );
                    },
                  ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onOpenSettingsTab();
                    },
                    icon: const Icon(Icons.settings, size: 18),
                    label: const Text('All Settings'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showTabsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  'Open Tabs (${_tabs.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _createNewTab(isIncognito: false);
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New tab'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _createNewTab(isIncognito: true);
                  },
                  icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                  label: const Text('Private'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _tabs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, idx) {
                  final t = _tabs[idx];
                  final selected = idx == _activeTabIndex;
                  return ListTile(
                    selected: selected,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                      ),
                    ),
                    leading: Icon(
                      t.isIncognito ? Icons.privacy_tip : Icons.public,
                      color: t.isIncognito ? Colors.deepPurpleAccent : null,
                    ),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      t.isNewTab
                          ? (t.isIncognito ? 'Private new tab' : 'New tab')
                          : (t.isIncognito ? 'Private • ${t.url}' : t.url),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _closeTab(idx);
                      },
                    ),
                    onTap: () {
                      _selectTab(idx);
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showResolutionPickerDialog(DetectedVideo video) {
    final nameController = TextEditingController(text: video.title);
    final defRes = widget.settings.defaultDownloadResolution;
    ResolutionPreset? selectedPreset = (video.isAudio || defRes == 'original')
        ? null
        : ResolutionPreset.all.firstWhere(
            (p) => p.id == defRes,
            orElse: () => ResolutionPreset.all[4],
          );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final estSelected = selectedPreset == null
                ? video.sourceSizeLabel
                : selectedPreset!.estimateSizeLabel(video.durationSeconds);

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 14,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              video.isAudio ? 'Save Audio File' : 'Choose Video Name & Resolution',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Format: ${video.typeBadge} • Resolution: ${video.resolutionLabel}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Duration: ${video.durationLabel} • Source Size: ${video.sourceSizeLabel}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: nameController,
                              decoration: const InputDecoration(
                                labelText: 'File Name',
                                border: OutlineInputBorder(),
                                isDense: true,
                                prefixIcon: Icon(Icons.edit_outlined),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Select Quality & Estimated Size',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  label: Text(
                                    video.height != null
                                        ? 'Original (${video.height}p • ${video.sourceSizeLabel})'
                                        : 'Original (${video.sourceSizeLabel})',
                                  ),
                                  selected: selectedPreset == null,
                                  onSelected: (_) =>
                                      setModalState(() => selectedPreset = null),
                                ),
                                ...ResolutionPreset.all.map(
                                  (preset) => ChoiceChip(
                                    label: Text(
                                      '${preset.id} (${preset.estimateSizeLabel(video.durationSeconds)})',
                                    ),
                                    selected: selectedPreset?.id == preset.id,
                                    onSelected: (_) => setModalState(
                                      () => selectedPreset = preset,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () async {
                          final chosenName = nameController.text.trim();
                          await widget.downloadManager.enqueueDownload(
                            video,
                            customName: chosenName.isEmpty
                                ? video.title
                                : chosenName,
                            targetResolution: selectedPreset,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          widget.onOpenDownloadsTab();
                        },
                        icon: const Icon(Icons.download),
                        label: Text(
                          selectedPreset == null
                              ? 'Download Original ($estSelected)'
                              : 'Download as ${selectedPreset!.id} MP4 ($estSelected)',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showStreamPreviewDialog(DetectedVideo video) {
    final safeUrl = video.url.replaceAll('"', '&quot;');
    final mediaTag = video.isAudio
        ? '<audio controls autoplay style="width:100%;" src="$safeUrl"></audio>'
        : '<video controls autoplay playsinline style="width:100%;max-height:55vh;background:#000;" src="$safeUrl"></video>';
    final html = '''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
  html, body { margin: 0; padding: 12px; background: #0d1117; color: #e6edf3; font-family: sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100%; box-sizing: border-box; }
</style>
</head>
<body>$mediaTag</body>
</html>
''';
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(
          video.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        content: SizedBox(
          width: 420,
          height: video.isAudio ? 110 : 260,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: InAppWebView(
              initialData: InAppWebViewInitialData(
                data: html,
                baseUrl: WebUri(video.pageUrl.isNotEmpty ? video.pageUrl : video.url),
              ),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                mediaPlaybackRequiresUserGesture: false,
                allowsInlineMediaPlayback: true,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogCtx);
              _showResolutionPickerDialog(video);
            },
            icon: const Icon(Icons.download, size: 18),
            label: Text(video.isAudio ? 'Download Audio' : 'Download'),
          ),
        ],
      ),
    );
  }

  void _showDetectedVideosSheet() {
    _activeTab.controller?.evaluateJavascript(
      source: 'if (window.__vidBrowserScanNow) window.__vidBrowserScanNow();',
    );
    final list = _activeTab.detectedVideos.values.toList().reversed.toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollController) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Detected Streams (${list.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        setState(() => _activeTab.clearDetected());
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: const Text('Clear'),
                    ),
                  ],
                ),
                const Text(
                  'Tracks direct MP4/WebM/MP3/M4A and non-DRM HLS (.m3u8) / DASH (.mpd) streams. DRM-protected streams are skipped.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_activeTab.hasDrmProtectedVideo) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock, size: 18, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Protected (DRM) video detected'
                            '${_activeTab.drmVideoTitle != null ? ': ${_activeTab.drmVideoTitle}' : ''}. '
                            'It plays in the browser but cannot be downloaded as a plain file — '
                            'use the provider\'s official offline/download option if available.',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: list.isEmpty
                      ? const Center(
                          child: Text(
                            'No downloadable video stream detected yet.\nPlay a video on the page to track it.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          itemCount: list.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, index) {
                            final v = list[index];
                            return Card(
                              child: ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    v.isAudio
                                        ? 'AUD'
                                        : v.streamType == StreamType.direct
                                            ? 'MP4'
                                            : v.streamType == StreamType.hls
                                                ? 'HLS'
                                                : 'MPD',
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ),
                                title: Text(
                                  v.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${v.typeBadge} • ${v.resolutionLabel} • ${v.durationLabel} • ${v.sourceSizeLabel}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (v.streamType == StreamType.direct)
                                      IconButton(
                                        tooltip: 'Preview',
                                        icon: const Icon(Icons.play_circle_outline),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _showStreamPreviewDialog(v);
                                        },
                                      ),
                                    FilledButton.icon(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _showResolutionPickerDialog(v);
                                      },
                                      icon: const Icon(Icons.download, size: 18),
                                      label: Text(v.isAudio ? 'Save' : 'Quality'),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
      ),
    );
  }

  void _showLibrarySheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => DefaultTabController(
        length: 2,
        child: SizedBox(
          height: 380,
          child: Column(
            children: [
              const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.bookmark), text: 'Bookmarks'),
                  Tab(icon: Icon(Icons.history), text: 'History'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _bookmarks.isEmpty
                        ? const Center(child: Text('No bookmarks yet'))
                        : ListView.builder(
                            itemCount: _bookmarks.length,
                            itemBuilder: (_, i) {
                              final b = _bookmarks[i];
                              return ListTile(
                                leading: const Icon(Icons.bookmark_border),
                                title: Text(b.title, maxLines: 1),
                                subtitle: Text(b.url, maxLines: 1),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _navigateToInput(b.url);
                                },
                              );
                            },
                          ),
                    _history.isEmpty
                        ? const Center(child: Text('No browsing history'))
                        : ListView.builder(
                            itemCount: _history.length,
                            itemBuilder: (_, i) {
                              final h = _history[i];
                              return ListTile(
                                leading: const Icon(Icons.history),
                                title: Text(h.title, maxLines: 1),
                                subtitle: Text(h.url, maxLines: 1),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _navigateToInput(h.url);
                                },
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    _urlController.dispose();
    _findController.dispose();
    super.dispose();
  }

  Widget _buildDesktopChrome(BuildContext context, BrowserTabModel tab) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stripBg = tab.isIncognito
        ? const Color(0xFF1F1830)
        : (isDark ? const Color(0xFF1B1C20) : const Color(0xFFEBEDF0));
    final toolbarBg = tab.isIncognito
        ? const Color(0xFF2B2240)
        : (isDark ? const Color(0xFF26272C) : Colors.white);
    final omniboxBg = tab.isIncognito
        ? const Color(0xFF1B142C)
        : (isDark ? const Color(0xFF1A1B1F) : const Color(0xFFF3F4F6));
    final isBookmarked =
        !tab.isNewTab && _bookmarks.any((b) => b.url == tab.url);
    final adBlockOn = widget.settings.adBlockEnabled;
    final videoCount = tab.detectedVideos.length;

    final bookmarksBarItems = _bookmarks.isNotEmpty
        ? _bookmarks
        : [
            BookmarkItem(title: 'YouTube', url: 'https://www.youtube.com'),
            BookmarkItem(title: 'GitHub', url: 'https://github.com'),
            BookmarkItem(title: 'Brave Search', url: 'https://search.brave.com'),
          ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 1. Desktop Tab Strip (Brave style)
        Container(
          height: 38,
          color: stripBg,
          padding: EdgeInsets.only(left: AppMeta.isMacOS ? 76 : 10, right: 8, top: 6),
          child: Row(
            children: [
              Expanded(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _tabs.length + 1,
                  itemBuilder: (_, idx) {
                    if (idx == _tabs.length) {
                      return Center(
                        child: IconButton(
                          tooltip: 'New tab',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 30,
                            minHeight: 30,
                          ),
                          icon: const Icon(Icons.add, size: 18),
                          onPressed: () => _createNewTab(isIncognito: false),
                        ),
                      );
                    }
                    final t = _tabs[idx];
                    final selected = idx == _activeTabIndex;
                    return GestureDetector(
                      onTap: () => _selectTab(idx),
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 110,
                          maxWidth: 210,
                        ),
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: selected ? toolbarBg : Colors.transparent,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(10),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (t.isIncognito)
                              const Icon(
                                Icons.privacy_tip,
                                size: 14,
                                color: Colors.deepPurpleAccent,
                              )
                            else
                              ClipRRect(
                                borderRadius: BorderRadius.circular(3),
                                child: Image.asset(
                                  'assets/icon/magic_browser_icon.png',
                                  width: 14,
                                  height: 14,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.shield,
                                    size: 14,
                                    color: Color(0xFFFF5500),
                                  ),
                                ),
                              ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                t.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _closeTab(idx),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.close, size: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              IconButton(
                tooltip: 'New Private Tab',
                icon: const Icon(Icons.privacy_tip_outlined, size: 17),
                onPressed: () => _createNewTab(isIncognito: true),
              ),
            ],
          ),
        ),

        // 2. Desktop Navigation & Omnibox Toolbar
        Container(
          height: 46,
          color: toolbarBg,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.chevron_left, size: 22),
                onPressed: () => tab.controller?.goBack(),
              ),
              IconButton(
                tooltip: 'Forward',
                icon: const Icon(Icons.chevron_right, size: 22),
                onPressed: () => tab.controller?.goForward(),
              ),
              IconButton(
                tooltip: 'Reload',
                icon: const Icon(Icons.refresh, size: 19),
                onPressed: () =>
                    tab.isNewTab ? setState(() {}) : tab.controller?.reload(),
              ),
              IconButton(
                tooltip: 'Bookmark this tab',
                icon: Icon(
                  isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                  size: 19,
                  color: isBookmarked ? const Color(0xFFFF5500) : null,
                ),
                onPressed: _toggleBookmark,
              ),
              const SizedBox(width: 4),
              // Wide Pill Omnibox with inline Shields + Video Sniffer badges
              Expanded(
                child: Container(
                  height: 34,
                  decoration: BoxDecoration(
                    color: omniboxBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark ? Colors.white12 : Colors.black12,
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(
                        tab.isIncognito ? Icons.privacy_tip : Icons.search,
                        size: 16,
                        color: tab.isIncognito
                            ? Colors.deepPurpleAccent
                            : Colors.grey,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _urlController,
                          textInputAction: TextInputAction.go,
                          onSubmitted: _navigateToInput,
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: tab.isIncognito
                                ? 'Search privately or enter URL'
                                : 'Search or type a URL',
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      // Inline Shields badge inside address bar
                      IconButton(
                        tooltip: 'Magic Shields (${tab.blockedAds} blocked)',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Badge(
                          isLabelVisible: adBlockOn && tab.blockedAds > 0,
                          label: Text(
                            tab.blockedAds > 99 ? '99+' : '${tab.blockedAds}',
                            style: const TextStyle(fontSize: 8.5),
                          ),
                          child: Icon(
                            adBlockOn ? Icons.shield : Icons.shield_outlined,
                            size: 17,
                            color: adBlockOn
                                ? const Color(0xFFFF5500)
                                : Colors.grey,
                          ),
                        ),
                        onPressed: _showShieldsPanel,
                      ),
                      // Inline Video Stream Sniffer badge (Brave Rewards spot)
                      IconButton(
                        tooltip: videoCount > 0
                            ? 'Download detected videos ($videoCount)'
                            : 'Video Stream Detector',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: Badge(
                          isLabelVisible: videoCount > 0,
                          label: Text(
                            '$videoCount',
                            style: const TextStyle(fontSize: 8.5),
                          ),
                          child: Icon(
                            Icons.download_for_offline_outlined,
                            size: 17,
                            color: videoCount > 0
                                ? const Color(0xFFFF5500)
                                : Colors.grey,
                          ),
                        ),
                        onPressed: _showDetectedVideosSheet,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Downloads',
                icon: const Icon(Icons.download_rounded, size: 19),
                onPressed: widget.onOpenDownloadsTab,
              ),
              IconButton(
                tooltip: 'Bookmarks & History',
                icon: const Icon(Icons.collections_bookmark_outlined, size: 18),
                onPressed: _showLibrarySheet,
              ),
              IconButton(
                tooltip: 'Picture-in-Picture',
                icon: const Icon(Icons.picture_in_picture_alt, size: 18),
                onPressed: _triggerPipMode,
              ),
              IconButton(
                tooltip: 'Menu',
                icon: const Icon(Icons.menu, size: 20),
                onPressed: _showBrowserMenu,
              ),
            ],
          ),
        ),

        // 3. Desktop Bookmarks Bar (Brave style)
        Container(
          height: 30,
          width: double.infinity,
          decoration: BoxDecoration(
            color: toolbarBg,
            border: Border(
              bottom: BorderSide(
                color: isDark ? Colors.white10 : Colors.black12,
              ),
            ),
          ),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: bookmarksBarItems.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (_, idx) {
              if (idx == 0) {
                return InkWell(
                  onTap: _showLibrarySheet,
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.apps_rounded, size: 16),
                  ),
                );
              }
              final item = bookmarksBarItems[idx - 1];
              return InkWell(
                onTap: () => _navigateToInput(item.url),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.public, size: 13, color: Colors.grey),
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 140),
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        if (tab.progress < 1.0 && !tab.isNewTab)
          LinearProgressIndicator(value: tab.progress, minHeight: 2.5),
      ],
    );
  }

  Widget _buildMobileTopBar(BuildContext context, BrowserTabModel tab) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barBg = tab.isIncognito
        ? const Color(0xFF2B2240)
        : (isDark ? const Color(0xFF1E1F24) : Colors.white);
    final omniboxBg = tab.isIncognito
        ? const Color(0xFF1B142C)
        : (isDark ? const Color(0xFF2C2D34) : const Color(0xFFF1F3F5));
    final adBlockOn = widget.settings.adBlockEnabled;
    final videoCount = tab.detectedVideos.length;

    return SafeArea(
      top: true,
      left: true,
      right: true,
      bottom: false,
      child: Container(
        color: barBg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: omniboxBg,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Magic Shields',
                            icon: Badge(
                              isLabelVisible: adBlockOn && tab.blockedAds > 0,
                              label: Text(
                                tab.blockedAds > 99
                                    ? '99+'
                                    : '${tab.blockedAds}',
                                style: const TextStyle(fontSize: 8.5),
                              ),
                              child: Icon(
                                adBlockOn
                                    ? Icons.shield
                                    : Icons.shield_outlined,
                                size: 19,
                                color: adBlockOn
                                    ? const Color(0xFFFF5500)
                                    : Colors.grey,
                              ),
                            ),
                            onPressed: _showShieldsPanel,
                          ),
                          Expanded(
                            child: TextField(
                              controller: _urlController,
                              textInputAction: TextInputAction.go,
                              onSubmitted: _navigateToInput,
                              style: const TextStyle(fontSize: 13.5),
                              decoration: InputDecoration(
                                hintText: tab.isIncognito
                                    ? 'Private search or URL'
                                    : 'Search or type URL',
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Detected Videos ($videoCount)',
                            icon: Badge(
                              isLabelVisible: videoCount > 0,
                              label: Text(
                                '$videoCount',
                                style: const TextStyle(fontSize: 8.5),
                              ),
                              child: Icon(
                                Icons.download_for_offline_outlined,
                                size: 19,
                                color: videoCount > 0
                                    ? const Color(0xFFFF5500)
                                    : Colors.grey,
                              ),
                            ),
                            onPressed: _showDetectedVideosSheet,
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Reload',
                    icon: const Icon(Icons.refresh, size: 21),
                    onPressed: () => tab.isNewTab
                        ? setState(() {})
                        : tab.controller?.reload(),
                  ),
                ],
              ),
            ),
            if (tab.progress < 1.0 && !tab.isNewTab)
              LinearProgressIndicator(value: tab.progress, minHeight: 2.5)
            else
              Divider(
                height: 1,
                thickness: 0.6,
                color: isDark ? Colors.white10 : Colors.black12,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileBottomBar(BuildContext context, BrowserTabModel tab) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barBg = tab.isIncognito
        ? const Color(0xFF2B2240)
        : (isDark ? const Color(0xFF1E1F24) : Colors.white);

    return SafeArea(
      top: false,
      left: true,
      right: true,
      bottom: true,
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: barBg,
          border: Border(
            top: BorderSide(
              color: isDark ? Colors.white10 : Colors.black12,
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back_ios_new, size: 18),
              onPressed: () => tab.controller?.goBack(),
            ),
            IconButton(
              tooltip: 'Forward',
              icon: const Icon(Icons.arrow_forward_ios, size: 18),
              onPressed: () => tab.controller?.goForward(),
            ),
            IconButton(
              tooltip: 'New tab',
              icon: const Icon(Icons.add_circle_outline, size: 24),
              onPressed: () => _createNewTab(isIncognito: false),
            ),
            IconButton(
              tooltip: 'Tabs (${_tabs.length})',
              onPressed: _showTabsSheet,
              icon: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border.all(
                    width: 1.7,
                    color: Theme.of(context).iconTheme.color ?? Colors.grey,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_tabs.length}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Menu',
              icon: const Icon(Icons.more_vert, size: 22),
              onPressed: _showBrowserMenu,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabContent(BrowserTabModel t, bool isDesktop) {
    if (t.isNewTab) {
      return NewTabPage(
        isIncognito: t.isIncognito,
        isDesktop: isDesktop,
        totalBlockedAds: _totalBlockedAds,
        adBlockEnabled: widget.settings.adBlockEnabled,
        bookmarks: _bookmarks,
        onSearchOrNavigate: _navigateToInput,
        onAddShortcut: _showAddShortcutDialog,
        onToggleShields: () async {
          await widget.settings
              .setAdBlockEnabled(!widget.settings.adBlockEnabled);
        },
        onOpenDownloads: widget.onOpenDownloadsTab,
        onOpenConverter: widget.onOpenConverterTab,
        onOpenIncognito: () => _createNewTab(isIncognito: true),
        onOpenSettings: widget.onOpenSettingsTab,
      );
    }

    final webView = InAppWebView(
      key: ValueKey(t.id),
      initialUrlRequest: URLRequest(url: WebUri(t.url)),
      pullToRefreshController: _pullToRefreshController,
      initialUserScripts: UnmodifiableListView<UserScript>([
        UserScript(
          source: kVideoSnifferUserScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          source: BackgroundMediaJs.keepPlayingInBackgroundScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          source: kContextMenuUserScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ]),
      initialSettings: _buildWebViewSettings(
        isIncognito: t.isIncognito,
        settings: widget.settings,
      ),
      onWebViewCreated: (controller) {
        t.controller = controller;
        controller.addJavaScriptHandler(
          handlerName: 'onVideoDetected',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map) {
              _registerDetectedVideo(t, args.first as Map);
            }
            return null;
          },
        );
        controller.addJavaScriptHandler(
          handlerName: 'onDrmDetected',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map && mounted && !t.hasDrmProtectedVideo) {
              final m = args.first as Map;
              setState(() {
                t.hasDrmProtectedVideo = true;
                t.drmVideoTitle = m['title']?.toString();
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    'Protected (DRM) video — it can play here but cannot be downloaded as a plain file. Use the site\'s official download/offline option if it offers one.',
                  ),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
            return null;
          },
        );
        controller.addJavaScriptHandler(
          handlerName: 'onVideoPlaybackChanged',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map && mounted) {
              final m = args.first as Map;
              final playing = m['isPlaying'] == true;
              final w = (m['width'] as num?)?.toInt();
              final h = (m['height'] as num?)?.toInt();
              if (t.isVideoPlaying != playing ||
                  (w != null && w > 0 && t.playingVideoWidth != w) ||
                  (h != null && h > 0 && t.playingVideoHeight != h)) {
                setState(() {
                  t.isVideoPlaying = playing;
                  if (w != null && w > 0) t.playingVideoWidth = w;
                  if (h != null && h > 0) t.playingVideoHeight = h;
                });
              }
            }
            return null;
          },
        );
        controller.addJavaScriptHandler(
          handlerName: 'onContextMenuRequested',
          callback: (args) {
            if (args.isNotEmpty && args.first is Map && mounted) {
              _showContextMenuSheet(t, args.first as Map);
            }
            return null;
          },
        );
      },
      onLongPressHitTestResult: (controller, hitTestResult) async {
        final extra = hitTestResult.extra;
        if (extra == null || extra.isEmpty || !mounted) return;
        final lower = extra.toLowerCase();
        final isVideo = lower.contains('.mp4') ||
            lower.contains('.webm') ||
            lower.contains('.m3u8');
        _showContextMenuSheet(t, {
          'type': isVideo ? 'video' : 'link',
          'href': extra,
          'src': isVideo ? extra : '',
          'text': t.title,
          'pageUrl': t.url,
        });
      },
      onFindResultReceived: (
        controller,
        activeMatchOrdinal,
        numberOfMatches,
        isDoneCounting,
      ) {
        if (!mounted) return;
        setState(() {
          _findMatches = numberOfMatches;
          _findActiveMatch = numberOfMatches > 0 ? activeMatchOrdinal + 1 : 0;
        });
      },
      onCreateWindow: (controller, createWindowAction) async {
        if (widget.settings.blockPopups) {
          setState(() => t.blockedAds++);
          return false;
        }
        final targetUrl = createWindowAction.request.url?.toString();
        if (targetUrl != null) {
          _createNewTab(
            isIncognito: t.isIncognito,
            initialUrl: targetUrl,
          );
        }
        return false;
      },
      onLoadStart: (controller, url) {
        if (url == null) return;
        setState(() {
          t.url = url.toString();
          t.loadError = null;
          if (t == _activeTab) _syncUrlController(t);
          t.clearDetected();
          t.isVideoPlaying = false;
          t.playingVideoWidth = null;
          t.playingVideoHeight = null;
        });
      },
      onTitleChanged: (controller, title) {
        if (title != null && title.trim().isNotEmpty && mounted) {
          setState(() => t.title = title.trim());
          if (!t.isIncognito) _persistNormalTabs();
        }
      },
      onLoadStop: (controller, url) async {
        _pullToRefreshController?.endRefreshing();
        await controller.evaluateJavascript(
          source: kVideoSnifferUserScript,
        );
        if (widget.settings.backgroundPlayEnabled) {
          await controller.evaluateJavascript(
            source: BackgroundMediaJs.keepPlayingInBackgroundScript,
          );
        }
        if (t.nightMode) {
          await controller.evaluateJavascript(
            source: BackgroundMediaJs.toggleNightModeScript,
          );
        }
        if (widget.settings.adBlockEnabled) {
          final removed = await controller.evaluateJavascript(
            source: AdBlockerService.cosmeticCleanupJs,
          );
          final numRemoved = int.tryParse(removed?.toString() ?? '0') ?? 0;
          if (numRemoved > 0 && mounted) {
            setState(() => t.blockedAds += numRemoved);
          }
        }
        if (url != null && !t.isIncognito) {
          await _recordHistory(t, t.title, url.toString());
          await _persistNormalTabs();
        }
      },
      onReceivedError: (controller, request, error) {
        if (!mounted) return;
        if (request.isForMainFrame == true) {
          setState(() {
            t.progress = 1.0;
            t.loadError = '${error.description} (${error.type.toNativeValue()})';
          });
        }
      },
      onLoadResource: (controller, resource) {
        final rUrl = resource.url?.toString() ?? '';
        final lower = rUrl.toLowerCase();
        if (lower.startsWith('http') &&
            (lower.contains('.mp4') ||
                lower.contains('.webm') ||
                lower.contains('.mkv') ||
                lower.contains('.mov') ||
                lower.contains('.m4v') ||
                lower.contains('.m3u8') ||
                lower.contains('.mpd'))) {
          _registerDetectedVideo(t, {
            'url': rUrl,
            'title': t.title,
            'pageUrl': t.url,
            'streamType': lower.contains('.m3u8')
                ? 'hls'
                : (lower.contains('.mpd') ? 'dash' : 'direct'),
            'mimeType': lower.contains('.webm')
                ? 'video/webm'
                : (lower.contains('.m3u8')
                    ? 'application/x-mpegURL'
                    : (lower.contains('.mpd')
                        ? 'application/dash+xml'
                        : 'video/mp4')),
          });
        }
      },
      onDownloadStartRequest: (controller, downloadStartRequest) async {
        final dUrl = downloadStartRequest.url.toString();
        final lower = dUrl.toLowerCase();
        if (lower.startsWith('http')) {
          await _registerDetectedVideo(t, {
            'url': dUrl,
            'title': downloadStartRequest.suggestedFilename ?? t.title,
            'pageUrl': t.url,
            'streamType': lower.contains('.m3u8')
                ? 'hls'
                : (lower.contains('.mpd') ? 'dash' : 'direct'),
            'mimeType': downloadStartRequest.mimeType ?? 'video/mp4',
          });
          if (mounted) _showDetectedVideosSheet();
        }
      },
      onProgressChanged: (_, progress) {
        if (!mounted) return;
        setState(() => t.progress = progress / 100);
      },
      shouldInterceptRequest: (controller, request) async {
        final reqUrl = request.url.toString();
        if (widget.settings.adBlockEnabled &&
            AdBlockerService.shouldBlockUrl(reqUrl)) {
          if (mounted) {
            setState(() => t.blockedAds++);
          }
          return WebResourceResponse(
            contentType: 'text/plain',
            data: null,
          );
        }

        final lower = reqUrl.toLowerCase();
        if (lower.contains('.mp4') ||
            lower.contains('.webm') ||
            lower.contains('.m3u8') ||
            lower.contains('.mpd')) {
          _registerDetectedVideo(t, {
            'url': reqUrl,
            'title': t.title,
            'pageUrl': t.url,
            'streamType': lower.contains('.m3u8')
                ? 'hls'
                : (lower.contains('.mpd') ? 'dash' : 'direct'),
            'mimeType': lower.contains('.webm')
                ? 'video/webm'
                : (lower.contains('.m3u8')
                    ? 'application/x-mpegURL'
                    : 'video/mp4'),
          });
        }
        return null;
      },
    );

    if (t.loadError == null) return webView;
    return Stack(
      fit: StackFit.expand,
      children: [
        webView,
        Container(
          color: Theme.of(context).scaffoldBackgroundColor,
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.grey),
                const SizedBox(height: 12),
                const Text(
                  'Unable to load this page',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  t.url,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 8),
                Text(
                  t.loadError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12.5, color: Colors.redAccent),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    setState(() => t.loadError = null);
                    _navigateToInput(t.url);
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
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
              if (!isDesktop && !_isInPipMode) _buildMobileBottomBar(context, tab),
            ],
          ),
        );
      },
    );
  }
}

class _MenuQuickIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MenuQuickIcon({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
