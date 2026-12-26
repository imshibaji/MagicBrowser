part of '../browser_screen.dart';

extension _BrowserDesktopChromeExt on _BrowserScreenState {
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
                            if (t.isVideoPlaying) ...[
                              Padding(
                                padding: const EdgeInsets.only(right: 4),
                                child: Icon(
                                  Icons.volume_up_rounded,
                                  size: 14,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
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
                    tab.isNewTab ? _rebuild(() {}) : tab.controller?.reload(),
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

}
