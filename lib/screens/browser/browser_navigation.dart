part of '../browser_screen.dart';

extension _BrowserNavigationExt on _BrowserScreenState {
  void _onSettingsChanged() {
    _applySettingsToActiveTab();
    if (mounted) _rebuild(() {});
  }

  Future<void> _applySettingsToActiveTab() async {
    final s = widget.settings;
    await _activeTab.controller?.setSettings(
      settings: _buildWebViewSettings(
        isIncognito: _activeTab.isIncognito,
        settings: s,
      ),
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
      useHybridComposition: true,
      incognito: isIncognito,
      cacheEnabled: !isIncognito,
      clearCache: isIncognito,
      cacheMode: isIncognito ? CacheMode.LOAD_NO_CACHE : CacheMode.LOAD_DEFAULT,
      domStorageEnabled: !isIncognito,
      databaseEnabled: !isIncognito,
      thirdPartyCookiesEnabled: !isIncognito,
      saveFormData: !isIncognito,
      userAgent: _desktopMode
          ? AppMeta.userAgentDesktop
          : AppMeta.userAgentMobile,
      preferredContentMode: _desktopMode
          ? UserPreferredContentMode.DESKTOP
          : UserPreferredContentMode.MOBILE,
      useShouldInterceptRequest: false,
      javaScriptCanOpenWindowsAutomatically: !settings.blockPopups,
      supportMultipleWindows: true,
      isInspectable: false,
      contentBlockers: settings.adBlockEnabled
          ? AdBlockerService.buildContentBlockers()
          : [],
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
      normalTabs.add(SavedTabItem(id: t.id, url: t.url, title: t.title));
    }
    if (normalTabs.isEmpty) {
      await _storage.saveOpenTabs([
        SavedTabItem(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          url: kNewTabUrl,
          title: 'New tab',
        ),
      ], 0);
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
    bool switchToTab = true,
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
    _rebuild(() {
      _tabs.add(tab);
      if (switchToTab) {
        for (final other in _tabs) {
          if (other != tab) other.isVideoPlaying = false;
        }
        _activeTabIndex = _tabs.length - 1;
        _syncUrlController(tab);
      }
    });
    if (switchToTab) {
      _syncActiveTabMedia();
    }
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
      _rebuild(() {
        _tabs[0] = replacement;
        _activeTabIndex = 0;
        _syncUrlController(replacement);
      });
      _persistNormalTabs();
      return;
    }
    _rebuild(() {
      _tabs.removeAt(index);
      if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      }
      _syncUrlController(_activeTab);
    });
    _syncActiveTabMedia();
    _persistNormalTabs();
  }

  void _syncActiveTabMedia() {
    for (int i = 0; i < _tabs.length; i++) {
      final t = _tabs[i];
      final isActive = i == _activeTabIndex;
      if (isActive) {
        t.controller?.evaluateJavascript(
          source: AdBlockerService.resumeActiveTabMediaJs,
        );
      } else {
        if (t.isVideoPlaying) {
          t.isVideoPlaying = false;
        }
        t.controller?.evaluateJavascript(
          source: AdBlockerService.pauseInactiveTabMediaJs,
        );
      }
    }
  }

  void _selectTab(int index) {
    _rebuild(() {
      _activeTabIndex = index;
      _syncUrlController(_activeTab);
      for (int i = 0; i < _tabs.length; i++) {
        if (i != index) _tabs[i].isVideoPlaying = false;
      }
    });
    _syncActiveTabMedia();
    _persistNormalTabs();
  }

  Future<void> _loadSavedData() async {
    final bm = await _storage.loadBookmarks();
    final hi = await _storage.loadHistory();
    final session = await _storage.loadOpenTabs();
    if (!mounted) return;
    _rebuild(() {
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
      _rebuild(() {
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
    _rebuild(() {
      tab.url = urlStr;
      tab.progress = 0.1;
      tab.loadError = null;
      tab.crossDomainRedirectCount = 0;
      tab.lastCrossDomainRedirectAt = null;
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

  Future<void> _toggleReaderMode() async {
    final res = await _activeTab.controller?.evaluateJavascript(
      source: BackgroundMediaJs.toggleReaderModeScript,
    );
    _rebuild(() => _activeTab.readerMode = res?.toString() == 'ON');
  }

  Future<void> _toggleNightMode() async {
    final res = await _activeTab.controller?.evaluateJavascript(
      source: BackgroundMediaJs.toggleNightModeScript,
    );
    _rebuild(() => _activeTab.nightMode = res?.toString() == 'ON');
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
    _rebuild(() {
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
              _rebuild(() {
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

  Future<void> _probeContentLengthIfMissing(
    BrowserTabModel tab,
    DetectedVideo video,
  ) async {
    if (video.streamType != StreamType.direct) return;
    if (video.contentLengthBytes != null && video.contentLengthBytes! > 0)
      return;
    try {
      final res = await _probeDio.head<void>(
        video.url,
        options: Options(
          headers: video.headers,
          validateStatus: (code) => code != null && code >= 200 && code < 400,
        ),
      );
      final cl = res.headers.value('content-length')?.trim();
      final ct = res.headers.value('content-type')?.trim();
      if (cl == null || cl.isEmpty) return;
      final parsed = int.tryParse(cl);
      if (parsed == null || parsed <= 0) return;
      if (!mounted) return;
      final current = tab.detectedVideos[video.url];
      if (current == null) return;
      final updated = DetectedVideo(
        url: current.url,
        title: current.title,
        pageUrl: current.pageUrl,
        streamType: current.streamType,
        mimeType: (ct != null && ct.isNotEmpty) ? ct : current.mimeType,
        width: current.width,
        height: current.height,
        durationSeconds: current.durationSeconds,
        posterUrl: current.posterUrl,
        contentLength: cl,
        headers: current.headers,
        isDrmProtected: current.isDrmProtected,
        detectedAt: current.detectedAt,
      );
      _rebuild(() => tab.detectedVideos[video.url] = updated);
    } catch (_) {
      // Ignore HEAD failures (servers that block HEAD still work on download).
    }
  }

  bool _isYouTubeUrl(String url) {
    try {
      final h = Uri.parse(url).host.toLowerCase();
      return h == 'youtube.com' ||
          h.endsWith('.youtube.com') ||
          h == 'youtu.be';
    } catch (_) {
      return false;
    }
  }

  Future<void> _registerDetectedVideo(
    BrowserTabModel tab,
    Map<dynamic, dynamic> data, {
    bool forceReplace = false,
  }) async {
    final url = data['url']?.toString() ?? '';
    if (url.isEmpty) return;
    if (_isYouTubeUrl(tab.url) || _isYouTubeUrl(url)) return;

    final incomingW = (data['width'] as num?)?.toInt();
    final incomingH = (data['height'] as num?)?.toInt();
    final incomingDur = (data['duration'] as num?)?.toDouble();
    final lowerUrl = url.toLowerCase();
    final isAudioMime = (data['mimeType']?.toString().toLowerCase() ?? '')
        .startsWith('audio/');
    if (!isAudioMime) {
      if (incomingDur != null && incomingDur > 0 && incomingDur < 10) return;
      if (RegExp(
        r'(thumb|thumbnail|thumbs|preview|previews|sprite|hover|teaser)',
      ).hasMatch(lowerUrl))
        return;
    }
    final incomingPoster = data['poster']?.toString().trim();
    final incomingLen = data['contentLength']?.toString().trim();
    final incomingTitle = data['title']?.toString().trim();
    final incomingMime = data['mimeType']?.toString().trim();

    final existing = tab.detectedVideos[url];
    if (existing != null) {
      final hasNewW = (incomingW ?? 0) > 0 && (existing.width ?? 0) == 0;
      final hasNewH = (incomingH ?? 0) > 0 && (existing.height ?? 0) == 0;
      final hasNewDur =
          (incomingDur ?? 0) > 0 && (existing.durationSeconds ?? 0) <= 0;
      final hasNewPoster =
          (incomingPoster?.isNotEmpty ?? false) &&
          (existing.posterUrl?.isEmpty ?? true);
      final hasNewLen =
          (incomingLen?.isNotEmpty ?? false) &&
          (existing.contentLength?.isEmpty ?? true);
      final hasBetterTitle =
          (incomingTitle?.isNotEmpty ?? false) &&
          incomingTitle != 'Web Video' &&
          incomingTitle != 'Web Audio' &&
          (existing.title.isEmpty ||
              existing.title == 'Web Video' ||
              existing.title == 'Web Audio');
      if (!hasNewW &&
          !hasNewH &&
          !hasNewDur &&
          !hasNewPoster &&
          !hasNewLen &&
          !hasBetterTitle)
        return;
      final merged = DetectedVideo(
        url: existing.url,
        title: hasBetterTitle ? incomingTitle! : existing.title,
        pageUrl: existing.pageUrl,
        streamType: existing.streamType,
        mimeType: (incomingMime != null && incomingMime.isNotEmpty)
            ? incomingMime
            : existing.mimeType,
        width: (incomingW ?? 0) > 0 ? incomingW : existing.width,
        height: (incomingH ?? 0) > 0 ? incomingH : existing.height,
        durationSeconds: (incomingDur ?? 0) > 0
            ? incomingDur
            : existing.durationSeconds,
        posterUrl: hasNewPoster ? incomingPoster : existing.posterUrl,
        contentLength: hasNewLen ? incomingLen : existing.contentLength,
        headers: existing.headers,
        isDrmProtected: existing.isDrmProtected || data['isDrm'] == true,
        detectedAt: existing.detectedAt,
      );
      if (!mounted) return;
      _rebuild(() => tab.detectedVideos[url] = merged);
      return;
    }

    final streamTypeRaw = data['streamType']?.toString() ?? 'direct';
    final StreamType streamType = streamTypeRaw == 'hls'
        ? StreamType.hls
        : (streamTypeRaw == 'dash' ? StreamType.dash : StreamType.direct);

    final cookieMap = <String, String>{};
    try {
      final videoCookies = await CookieManager.instance().getCookies(
        url: WebUri(url),
      );
      for (final c in videoCookies) {
        cookieMap[c.name] = c.value;
      }
      if (tab.url.startsWith('http')) {
        final pageCookies = await CookieManager.instance().getCookies(
          url: WebUri(tab.url),
        );
        for (final c in pageCookies) {
          cookieMap.putIfAbsent(c.name, () => c.value);
        }
      }
    } catch (_) {}
    final cookieHeader = cookieMap.entries
        .map((e) => '${e.key}=${e.value}')
        .join('; ');

    String origin = '';
    try {
      final pageUri = Uri.parse(tab.url);
      if (pageUri.hasScheme && pageUri.host.isNotEmpty) {
        origin = '${pageUri.scheme}://${pageUri.host}';
      }
    } catch (_) {}

    final headers = <String, String>{
      'User-Agent': _desktopMode
          ? AppMeta.userAgentDesktop
          : AppMeta.userAgentMobile,
      if (tab.url.startsWith('http')) 'Referer': tab.url,
      if (origin.isNotEmpty) 'Origin': origin,
      if (cookieHeader.isNotEmpty) 'Cookie': cookieHeader,
    };

    final video = DetectedVideo(
      url: url,
      title: (incomingTitle != null && incomingTitle.isNotEmpty)
          ? incomingTitle
          : tab.title,
      pageUrl: data['pageUrl']?.toString() ?? tab.url,
      streamType: streamType,
      mimeType: (incomingMime != null && incomingMime.isNotEmpty)
          ? incomingMime
          : 'video/mp4',
      width: incomingW,
      height: incomingH,
      durationSeconds: incomingDur,
      posterUrl: incomingPoster,
      contentLength: incomingLen,
      headers: headers,
      isDrmProtected: data['isDrm'] == true,
    );

    if (!mounted) return;
    _rebuild(() {
      double score(DetectedVideo v) =>
          (v.durationSeconds ?? 0) * 10 +
          ((v.width ?? 0) * (v.height ?? 0)) / 10000;
      if (forceReplace ||
          tab.detectedVideos.isEmpty ||
          score(video) >= score(tab.detectedVideos.values.first)) {
        tab.detectedVideos
          ..clear()
          ..[url] = video;
      }
    });
    if (video.streamType == StreamType.direct &&
        (video.contentLengthBytes == null || video.contentLengthBytes! <= 0)) {
      unawaited(_probeContentLengthIfMissing(tab, video));
    }
  }
}
