part of '../browser_screen.dart';

extension _BrowserWebViewExt on _BrowserScreenState {
  Widget _buildTabContent(BrowserTabModel t, bool isDesktop) {
    // On mobile, avoid holding heavy native WebView surfaces for idle background tabs.
    if (!isDesktop && t != _activeTab && !t.isNewTab && !t.isVideoPlaying) {
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: const SizedBox.expand(),
      );
    }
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
        if (widget.settings.adBlockEnabled)
          UserScript(
            source: AdBlockerService.youtubeAdCleanupJs,
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          ),
        if (widget.settings.adBlockEnabled || widget.settings.blockPopups)
          UserScript(
            source: AdBlockerService.popupAndRedirectShieldJs,
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          ),
        UserScript(
          source: kContextMenuUserScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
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
              _rebuild(() {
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
                _rebuild(() {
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
        if (!mounted) return;
        final type = hitTestResult.type;
        // Let native OS text selection handles work undisturbed on text/inputs
        if (type == InAppWebViewHitTestResultType.UNKNOWN_TYPE ||
            type == InAppWebViewHitTestResultType.EDIT_TEXT_TYPE) {
          return;
        }
        final extra = hitTestResult.extra ?? '';
        Map<dynamic, dynamic>? domInfo;
        try {
          final res = await controller.evaluateJavascript(
            source: 'window.__vbGetLastTouchTarget ? window.__vbGetLastTouchTarget() : null;',
          );
          if (res is Map) domInfo = res;
        } catch (_) {}

        final domHref = domInfo?['href']?.toString() ?? '';
        final domSrc = domInfo?['src']?.toString() ?? '';
        final domText = domInfo?['text']?.toString() ?? '';
        final isImgAnchor = type == InAppWebViewHitTestResultType.SRC_IMAGE_ANCHOR_TYPE;
        final isImgOnly = type == InAppWebViewHitTestResultType.IMAGE_TYPE;
        final isAnchor = type == InAppWebViewHitTestResultType.SRC_ANCHOR_TYPE;

        String href = domHref;
        String src = domSrc;
        bool isImage = domInfo?['isImage'] == true || isImgAnchor || isImgOnly;

        if (isAnchor && href.isEmpty && extra.isNotEmpty) {
          href = extra;
        } else if ((isImgAnchor || isImgOnly) && src.isEmpty && extra.isNotEmpty) {
          src = extra;
        }

        if (href.isEmpty && src.isEmpty) return;
        final lowerSrc = src.toLowerCase();
        final isVideo = lowerSrc.contains('.mp4') ||
            lowerSrc.contains('.webm') ||
            lowerSrc.contains('.m3u8');
        if (isVideo) isImage = false;

        final kind = isVideo
            ? 'video'
            : (href.isNotEmpty
                ? (src.isNotEmpty ? 'image_link' : 'link')
                : 'image');

        if (!mounted) return;
        _showContextMenuSheet(t, {
          'type': kind,
          'href': href,
          'src': src,
          'isImage': isImage,
          'text': domText.isNotEmpty ? domText : t.title,
          'x': (domInfo?['x'] as num?)?.toDouble() ?? 0,
          'y': (domInfo?['y'] as num?)?.toDouble() ?? 0,
        });
      },
      onFindResultReceived: (
        controller,
        activeMatchOrdinal,
        numberOfMatches,
        isDoneCounting,
      ) {
        if (!mounted) return;
        _rebuild(() {
          _findMatches = numberOfMatches;
          _findActiveMatch = numberOfMatches > 0 ? activeMatchOrdinal + 1 : 0;
        });
      },
      shouldOverrideUrlLoading: (controller, navigationAction) async {
        final reqUrl = navigationAction.request.url?.toString() ?? '';
        if (!reqUrl.startsWith('http://') && !reqUrl.startsWith('https://')) {
          return NavigationActionPolicy.ALLOW;
        }
        if (widget.settings.adBlockEnabled &&
            AdBlockerService.shouldBlockUrl(reqUrl)) {
          _rebuild(() => t.blockedAds++);
          return NavigationActionPolicy.CANCEL;
        }
        if (widget.settings.blockPopups &&
            navigationAction.isForMainFrame &&
            navigationAction.hasGesture == false &&
            t.url.startsWith('http')) {
          try {
            final curHost = Uri.parse(t.url).host.toLowerCase();
            final nextHost = Uri.parse(reqUrl).host.toLowerCase();
            if (curHost.isNotEmpty &&
                nextHost.isNotEmpty &&
                curHost != nextHost &&
                !nextHost.endsWith('.$curHost') &&
                !curHost.endsWith('.$nextHost')) {
              _rebuild(() => t.blockedAds++);
              _createNewTab(
                isIncognito: t.isIncognito,
                initialUrl: reqUrl,
                switchToTab: false,
              );
              return NavigationActionPolicy.CANCEL;
            }
          } catch (_) {}
        }
        return NavigationActionPolicy.ALLOW;
      },
      onCreateWindow: (controller, createWindowAction) async {
        final targetUrl = createWindowAction.request.url?.toString() ?? '';
        if (widget.settings.adBlockEnabled &&
            AdBlockerService.shouldBlockUrl(targetUrl)) {
          _rebuild(() => t.blockedAds++);
          return false;
        }
        if (widget.settings.blockPopups) {
          _rebuild(() => t.blockedAds++);
          if (targetUrl.startsWith('http://') || targetUrl.startsWith('https://')) {
            _createNewTab(
              isIncognito: t.isIncognito,
              initialUrl: targetUrl,
              switchToTab: false,
            );
          }
          return false;
        }
        if (targetUrl.isNotEmpty) {
          _createNewTab(
            isIncognito: t.isIncognito,
            initialUrl: targetUrl,
          );
        }
        return false;
      },
      onLoadStart: (controller, url) {
        if (url == null) return;
        _rebuild(() {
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
          _rebuild(() => t.title = title.trim());
          if (!t.isIncognito) _persistNormalTabs();
        }
      },
      onLoadStop: (controller, url) async {
        _pullToRefreshController?.endRefreshing();
        final hasSniffer = await controller.evaluateJavascript(
          source: '!!window.__vidBrowserSnifferInstalled',
        );
        if (hasSniffer != true) {
          await controller.evaluateJavascript(source: kVideoSnifferUserScript);
        }
        if (widget.settings.backgroundPlayEnabled) {
          try {
            await controller.evaluateJavascript(
              source: 'window.__vbAllowBackgroundPlay = true;',
            );
          } catch (_) {}
        }
        if (t.nightMode) {
          await controller.evaluateJavascript(
            source: BackgroundMediaJs.toggleNightModeScript,
          );
        }
        try {
          final hasCtx = await controller.evaluateJavascript(
            source: '!!window.__vbContextMenuInstalled',
          );
          if (hasCtx != true) {
            await controller.evaluateJavascript(source: kContextMenuUserScript);
          }
        } catch (_) {}
        if (widget.settings.adBlockEnabled || widget.settings.blockPopups) {
          try {
            await controller.evaluateJavascript(
              source: AdBlockerService.popupAndRedirectShieldJs,
            );
          } catch (_) {}
        }
        if (widget.settings.adBlockEnabled) {
          final removed = await controller.evaluateJavascript(
            source: AdBlockerService.cosmeticCleanupJs,
          );
          final numRemoved = int.tryParse(removed?.toString() ?? '0') ?? 0;
          if (numRemoved > 0 && mounted) {
            _rebuild(() => t.blockedAds += numRemoved);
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
          _rebuild(() {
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
        if (!lower.startsWith('http')) return;
        final mime = (downloadStartRequest.mimeType ?? '').toLowerCase();
        final isMedia = mime.startsWith('video/') ||
            mime.startsWith('audio/') ||
            mime.contains('mpegurl') ||
            mime.contains('dash+xml') ||
            RegExp(r'\.(mp4|webm|mkv|mov|m4v|m3u8|mpd|mp3|m4a|aac|ogg|wav|flac)(\?.*|#.*)?$').hasMatch(lower);
        final fileName = downloadStartRequest.suggestedFilename?.trim();
        final title = (fileName != null && fileName.isNotEmpty) ? fileName : t.title;
        if (isMedia) {
          await _registerDetectedVideo(t, {
            'url': dUrl,
            'title': title,
            'pageUrl': t.url,
            'streamType': lower.contains('.m3u8')
                ? 'hls'
                : (lower.contains('.mpd') ? 'dash' : 'direct'),
            'mimeType': mime.isNotEmpty ? mime : 'video/mp4',
          });
          if (mounted) _showDetectedVideosSheet();
        } else {
          final fileItem = DetectedVideo(
            url: dUrl,
            title: title,
            pageUrl: t.url,
            streamType: StreamType.direct,
            mimeType: mime.isNotEmpty ? mime : 'application/octet-stream',
          );
          await widget.downloadManager.enqueueDownload(fileItem, customName: title);
        }
      },
      onProgressChanged: (_, progress) {
        if (!mounted) return;
        final next = progress / 100;
        if (progress >= 100 || (next - t.progress).abs() >= 0.05) {
          _rebuild(() => t.progress = next);
        }
      },
      onRenderProcessGone: (controller, detail) async {
        if (!mounted) return;
        try {
          if (t.url.startsWith('http')) {
            await controller.reload();
          }
        } catch (_) {}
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
                    _rebuild(() => t.loadError = null);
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

}
