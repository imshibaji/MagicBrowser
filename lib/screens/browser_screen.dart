import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../config/app_meta.dart';
import '../models/video_models.dart';
import '../services/ad_blocker_service.dart';
import '../services/background_media_js.dart';
import '../services/browser_settings_service.dart';
import '../services/browser_storage_service.dart';
import '../services/download_manager.dart';
import '../services/pip_service.dart';
import '../services/video_sniffer_js.dart';

class BrowserTabModel {
  final String id;
  final bool isIncognito;
  String url;
  String title;
  double progress;
  int blockedAds;
  bool readerMode;
  bool nightMode;
  InAppWebViewController? controller;
  final Map<String, DetectedVideo> detectedVideos = {};

  BrowserTabModel({
    required this.id,
    required this.isIncognito,
    required this.url,
    this.title = 'New Tab',
    this.progress = 0,
    this.blockedAds = 0,
    this.readerMode = false,
    this.nightMode = false,
  });
}

class BrowserScreen extends StatefulWidget {
  final DownloadManager downloadManager;
  final BrowserSettingsService settings;
  final VoidCallback onOpenDownloadsTab;
  final VoidCallback onOpenSettingsTab;

  const BrowserScreen({
    super.key,
    required this.downloadManager,
    required this.settings,
    required this.onOpenDownloadsTab,
    required this.onOpenSettingsTab,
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
  int _findMatches = 0;
  int _findActiveMatch = 0;

  late final PullToRefreshController _pullToRefreshController;

  BrowserTabModel get _activeTab => _tabs[_activeTabIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _desktopMode = widget.settings.desktopModeDefault;
    _pullToRefreshController = PullToRefreshController(
      onRefresh: () async {
        await _activeTab.controller?.reload();
      },
    );
    _createNewTab(isIncognito: false, initialUrl: AppMeta.homeUrl);
    _loadSavedData();
    widget.settings.addListener(_onSettingsChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Auto-enter native Android PiP when the user minimizes the app while a video is present
    if (state == AppLifecycleState.inactive &&
        widget.settings.autoPipOnMinimize &&
        _activeTab.detectedVideos.isNotEmpty) {
      PipService.enterNativePip();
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
      useHybridComposition: true,
      incognito: isIncognito,
      cacheEnabled: !isIncognito,
      saveFormData: !isIncognito,
      userAgent:
          _desktopMode ? AppMeta.userAgentDesktop : AppMeta.userAgentMobile,
      preferredContentMode: _desktopMode
          ? UserPreferredContentMode.DESKTOP
          : UserPreferredContentMode.MOBILE,
      useShouldInterceptRequest: true,
      javaScriptCanOpenWindowsAutomatically: !settings.blockPopups,
      supportMultipleWindows: true,
      contentBlockers:
          settings.adBlockEnabled ? AdBlockerService.buildContentBlockers() : [],
    );
  }

  void _createNewTab({
    required bool isIncognito,
    String? initialUrl,
  }) {
    final url = initialUrl ?? AppMeta.homeUrl;
    final tab = BrowserTabModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      isIncognito: isIncognito,
      url: url,
      title: isIncognito ? 'Private Tab' : 'New Tab',
      nightMode: widget.settings.nightModeWebDefault,
    );
    setState(() {
      _tabs.add(tab);
      _activeTabIndex = _tabs.length - 1;
      _urlController.text = url;
    });
  }

  void _closeTab(int index) {
    if (_tabs.length == 1) {
      _createNewTab(isIncognito: false, initialUrl: AppMeta.homeUrl);
      setState(() => _tabs.removeAt(0));
      _activeTabIndex = 0;
      return;
    }
    setState(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      }
      _urlController.text = _activeTab.url;
    });
  }

  Future<void> _loadSavedData() async {
    final bm = await _storage.loadBookmarks();
    final hi = await _storage.loadHistory();
    if (!mounted) return;
    setState(() {
      _bookmarks = bm;
      _history = hi;
    });
  }

  void _navigateToInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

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

    _activeTab.controller?.loadUrl(
      urlRequest: URLRequest(
        url: WebUri.uri(target),
        headers: widget.settings.sendDoNotTrack ? const {'DNT': '1'} : null,
      ),
    );
    FocusScope.of(context).unfocus();
  }

  Future<void> _triggerPipMode() async {
    // 1. Try native Android PiP mini-window first (works for YouTube & any site)
    final nativeEntered = await PipService.enterNativePip();
    if (nativeEntered) return;

    // 2. Fallback to HTML5 video.requestPictureInPicture()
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
    if (tab.isIncognito || url.isEmpty || url == 'about:blank') return;
    _history.removeWhere((h) => h.url == url);
    _history.insert(0, BookmarkItem(title: title, url: url));
    if (_history.length > 100) {
      _history = _history.sublist(0, 100);
    }
    await _storage.saveHistory(_history);
  }

  Future<void> _toggleBookmark() async {
    final currentUrl = _activeTab.url;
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

  Future<void> _registerDetectedVideo(
    BrowserTabModel tab,
    Map<dynamic, dynamic> data,
  ) async {
    final url = data['url']?.toString() ?? '';
    if (url.isEmpty || tab.detectedVideos.containsKey(url)) return;

    final streamTypeRaw = data['streamType']?.toString() ?? 'direct';
    final StreamType streamType = streamTypeRaw == 'hls'
        ? StreamType.hls
        : (streamTypeRaw == 'dash' ? StreamType.dash : StreamType.direct);

    String cookieHeader = '';
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(url),
      );
      cookieHeader = cookies.map((c) => '${c.name}=${c.value}').join('; ');
    } catch (_) {}

    final headers = <String, String>{
      'User-Agent':
          _desktopMode ? AppMeta.userAgentDesktop : AppMeta.userAgentMobile,
      'Referer': tab.url,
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
    );

    if (!mounted) return;
    setState(() {
      tab.detectedVideos[url] = video;
    });
  }

  void _showQuickToolsSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _ToolTile(
              icon: Icons.picture_in_picture_alt,
              label: 'Mini Player\n(PiP)',
              onTap: () {
                Navigator.pop(ctx);
                _triggerPipMode();
              },
            ),
            _ToolTile(
              icon: Icons.search,
              label: 'Find in\nPage',
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _showFindBar = true);
              },
            ),
            _ToolTile(
              icon: Icons.menu_book_outlined,
              label: _activeTab.readerMode ? 'Exit\nReader' : 'Reader\nMode',
              active: _activeTab.readerMode,
              onTap: () {
                Navigator.pop(ctx);
                _toggleReaderMode();
              },
            ),
            _ToolTile(
              icon: Icons.dark_mode_outlined,
              label: _activeTab.nightMode ? 'Day\nMode' : 'Night\nWeb',
              active: _activeTab.nightMode,
              onTap: () {
                Navigator.pop(ctx);
                _toggleNightMode();
              },
            ),
            _ToolTile(
              icon: _desktopMode ? Icons.smartphone : Icons.desktop_windows,
              label: _desktopMode ? 'Mobile\nSite' : 'Desktop\nSite',
              active: _desktopMode,
              onTap: () async {
                Navigator.pop(ctx);
                setState(() => _desktopMode = !_desktopMode);
                await _applySettingsToActiveTab();
                await _activeTab.controller?.reload();
              },
            ),
            _ToolTile(
              icon: Icons.collections_bookmark_outlined,
              label: 'History &\nBookmarks',
              onTap: () {
                Navigator.pop(ctx);
                _showLibrarySheet();
              },
            ),
          ],
        ),
      ),
    );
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
                      color: s.adBlockEnabled ? Colors.deepOrange : Colors.grey,
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Browser Shields',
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
                  label: const Text('New Tab'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _createNewTab(isIncognito: true);
                  },
                  icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                  label: const Text('Incognito'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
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
                      t.isIncognito ? 'Incognito • ${t.url}' : t.url,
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
                      setState(() {
                        _activeTabIndex = idx;
                        _urlController.text = t.url;
                      });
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
    ResolutionPreset? selectedPreset = defRes == 'original'
        ? null
        : ResolutionPreset.all.firstWhere(
            (p) => p.id == defRes,
            orElse: () => ResolutionPreset.all[4],
          );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose Video Name & Resolution',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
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
                      'Select Resolution (${video.typeBadge})',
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
                                ? 'Original (${video.height}p)'
                                : 'Original',
                          ),
                          selected: selectedPreset == null,
                          onSelected: (_) =>
                              setModalState(() => selectedPreset = null),
                        ),
                        ...ResolutionPreset.all.map(
                          (preset) => ChoiceChip(
                            label: Text(preset.id),
                            selected: selectedPreset?.id == preset.id,
                            onSelected: (_) =>
                                setModalState(() => selectedPreset = preset),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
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
                              ? 'Download Original'
                              : 'Download as ${selectedPreset!.id} MP4',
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

  void _showDetectedVideosSheet() {
    final list = _activeTab.detectedVideos.values.toList().reversed.toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollController) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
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
                        setState(() => _activeTab.detectedVideos.clear());
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: const Text('Clear'),
                    ),
                  ],
                ),
                const Text(
                  'Tracks direct MP4/WebM and non-DRM HLS (.m3u8) / DASH (.mpd) streams directly. DRM-protected streams are skipped.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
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
                                    v.streamType == StreamType.direct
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
                                  '${v.typeBadge} • ${v.resolutionLabel} • ${v.durationLabel}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                trailing: FilledButton.icon(
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _showResolutionPickerDialog(v);
                                  },
                                  icon: const Icon(Icons.download, size: 18),
                                  label: const Text('Quality'),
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

  @override
  Widget build(BuildContext context) {
    final tab = _activeTab;
    final count = tab.detectedVideos.length;
    final isBookmarked = _bookmarks.any((b) => b.url == tab.url);
    final adBlockOn = widget.settings.adBlockEnabled;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: tab.isIncognito ? const Color(0xFF2B2240) : null,
        titleSpacing: 6,
        title: TextField(
          controller: _urlController,
          textInputAction: TextInputAction.go,
          onSubmitted: _navigateToInput,
          style: const TextStyle(fontSize: 13.5),
          decoration: InputDecoration(
            hintText: tab.isIncognito
                ? 'Private search or URL'
                : 'Search or enter website URL',
            filled: true,
            isDense: true,
            prefixIcon: tab.isIncognito
                ? const Icon(
                    Icons.privacy_tip,
                    size: 16,
                    color: Colors.deepPurpleAccent,
                  )
                : null,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              icon: const Icon(Icons.arrow_forward, size: 18),
              onPressed: () => _navigateToInput(_urlController.text),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Browser Shields',
            icon: Badge(
              isLabelVisible: adBlockOn && tab.blockedAds > 0,
              label: Text(
                tab.blockedAds > 99 ? '99+' : '${tab.blockedAds}',
                style: const TextStyle(fontSize: 9),
              ),
              child: Icon(
                adBlockOn ? Icons.shield : Icons.shield_outlined,
                color: adBlockOn ? Colors.deepOrange : Colors.grey,
              ),
            ),
            onPressed: _showShieldsPanel,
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
                  width: 1.8,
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
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: tab.progress < 1.0
              ? LinearProgressIndicator(value: tab.progress, minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: Column(
        children: [
          if (_showFindBar)
            Material(
              elevation: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                      onPressed: () => tab.controller?.findNext(forward: false),
                    ),
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_down),
                      onPressed: () => tab.controller?.findNext(forward: true),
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
            child: IndexedStack(
              index: _activeTabIndex,
              children: _tabs.map((t) {
                return InAppWebView(
                  key: ValueKey(t.id),
                  initialUrlRequest: URLRequest(url: WebUri(t.url)),
                  pullToRefreshController: _pullToRefreshController,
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
                      _findActiveMatch =
                          numberOfMatches > 0 ? activeMatchOrdinal + 1 : 0;
                    });
                  },
                  onCreateWindow: (controller, createWindowAction) async {
                    if (widget.settings.blockPopups) {
                      setState(() => t.blockedAds++);
                      return false;
                    }
                    final targetUrl =
                        createWindowAction.request.url?.toString();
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
                      if (t == _activeTab) _urlController.text = t.url;
                      t.detectedVideos.clear();
                    });
                  },
                  onTitleChanged: (controller, title) {
                    if (title != null && title.trim().isNotEmpty) {
                      t.title = title.trim();
                    }
                  },
                  onLoadStop: (controller, url) async {
                    _pullToRefreshController.endRefreshing();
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
                      final numRemoved =
                          int.tryParse(removed?.toString() ?? '0') ?? 0;
                      if (numRemoved > 0 && mounted) {
                        setState(() => t.blockedAds += numRemoved);
                      }
                    }
                    if (url != null) {
                      await _recordHistory(t, t.title, url.toString());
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
              }).toList(),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                    onPressed: () => tab.controller?.goBack(),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_ios, size: 18),
                    onPressed: () => tab.controller?.goForward(),
                  ),
                  IconButton(
                    tooltip: 'Picture-in-Picture / Mini Player',
                    icon: const Icon(Icons.picture_in_picture_alt, size: 20),
                    onPressed: _triggerPipMode,
                  ),
                  IconButton(
                    icon: Icon(
                      isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                      color: isBookmarked ? Colors.amber : null,
                    ),
                    onPressed: _toggleBookmark,
                  ),
                  IconButton(
                    tooltip: 'More Tools',
                    icon: const Icon(Icons.more_horiz),
                    onPressed: _showQuickToolsSheet,
                  ),
                  IconButton(
                    icon: const Icon(Icons.home_outlined),
                    onPressed: () => _navigateToInput(AppMeta.homeUrl),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 44),
        child: FloatingActionButton.extended(
          onPressed: _showDetectedVideosSheet,
          backgroundColor: count > 0
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.surfaceContainerHighest,
          foregroundColor: count > 0
              ? Theme.of(context).colorScheme.onPrimary
              : Theme.of(context).colorScheme.onSurface,
          icon: const Icon(Icons.download_for_offline),
          label: Text(count > 0 ? 'Download ($count)' : 'No Video'),
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _ToolTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 96,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: active
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: active ? scheme.primary : null),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
