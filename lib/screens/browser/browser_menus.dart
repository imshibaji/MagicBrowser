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
                    if (widget.onOpenVideoEditorTab != null)
                      _MenuQuickIcon(
                        icon: Icons.content_cut_rounded,
                        label: 'Edit',
                        onTap: () {
                          Navigator.pop(ctx);
                          widget.onOpenVideoEditorTab!();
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
    final isImage = data['isImage'] == true || kind == 'image' || kind == 'image_link';
    final hasLink = href.isNotEmpty;
    final hasImage = isImage && src.isNotEmpty;
    final label = data['text']?.toString().trim() ?? '';
    final hasLinkOrMedia = hasLink || src.isNotEmpty;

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
      if (hasLink) ...[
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
      if (hasImage) ...[
        if (hasLink) const PopupMenuDivider(height: 8),
        const PopupMenuItem(
          value: 'open_image_new_tab',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.image_outlined, size: 17),
              SizedBox(width: 10),
              Text('Open image in new tab', style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'copy_image',
          height: 36,
          child: Row(
            children: [
              Icon(Icons.copy_all_outlined, size: 17),
              SizedBox(width: 10),
              Text('Copy image address', style: TextStyle(fontSize: 13)),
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
        if (href.isNotEmpty) {
          _createNewTab(isIncognito: tab.isIncognito, initialUrl: href);
        }
        break;
      case 'new_private_tab':
        if (href.isNotEmpty) {
          _createNewTab(isIncognito: true, initialUrl: href);
        }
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
        if (href.isNotEmpty) {
          _createNewTab(isIncognito: tab.isIncognito, initialUrl: href);
        }
        break;
      case 'open_image_new_tab':
        if (src.isNotEmpty) {
          _createNewTab(isIncognito: tab.isIncognito, initialUrl: src);
        }
        break;
      case 'copy_image':
        if (src.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: src));
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Image address copied'),
              duration: Duration(seconds: 2),
            ),
          );
        }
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
        await Clipboard.setData(ClipboardData(text: href.isNotEmpty ? href : tab.url));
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
