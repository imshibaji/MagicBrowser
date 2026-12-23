part of '../browser_screen.dart';

extension _BrowserMenusExt on _BrowserScreenState {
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
                    _rebuild(() => _showFindBar = true);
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
                    _rebuild(() => _desktopMode = !_desktopMode);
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
