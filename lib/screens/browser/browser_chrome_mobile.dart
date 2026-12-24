part of '../browser_screen.dart';

extension _BrowserMobileChromeExt on _BrowserScreenState {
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
                        ? _rebuild(() {})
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
        child: AnimatedBuilder(
          animation: widget.downloadManager,
          builder: (context, _) {
            final activeDl = widget.downloadManager.tasks
                .where((t) =>
                    t.status == TaskStatus.running ||
                    t.status == TaskStatus.converting ||
                    t.status == TaskStatus.queued)
                .length;
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                IconButton(
                  tooltip: 'Home / Browser',
                  icon: const Icon(Icons.home_outlined, size: 22),
                  onPressed: () => _navigateToInput(kNewTabUrl),
                ),
                IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                  onPressed: () => tab.controller?.goBack(),
                ),
                IconButton(
                  tooltip: 'Downloads',
                  onPressed: widget.onOpenDownloadsTab,
                  icon: Badge(
                    isLabelVisible: activeDl > 0,
                    label: Text('$activeDl', style: const TextStyle(fontSize: 9)),
                    child: const Icon(Icons.download_rounded, size: 23),
                  ),
                ),
                IconButton(
                  tooltip: 'Tabs (${_tabs.length})',
                  onPressed: _showTabsSheet,
                  icon: Container(
                    width: 22,
                    height: 22,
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
                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Menu',
                  icon: const Icon(Icons.more_vert, size: 22),
                  onPressed: _showBrowserMenu,
                ),
              ],
            );
          },
        ),
      ),
    );
  }


  Widget _buildBackgroundDownloadBar() {
    return AnimatedBuilder(
      animation: widget.downloadManager,
      builder: (context, _) {
        final active = widget.downloadManager.tasks
            .where((t) =>
                t.status == TaskStatus.running ||
                t.status == TaskStatus.converting ||
                t.status == TaskStatus.queued)
            .toList();
        if (active.isEmpty) return const SizedBox.shrink();
        final top = active.first;
        final extra = active.length - 1;
        final pct = (top.progress * 100).clamp(0, 100).toStringAsFixed(0);
        final cs = Theme.of(context).colorScheme;
        return Material(
          color: cs.surfaceContainerHighest,
          elevation: 2,
          child: InkWell(
            onTap: widget.onOpenDownloadsTab,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        top.status == TaskStatus.converting
                            ? Icons.tune
                            : Icons.downloading_rounded,
                        size: 18,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          extra > 0
                              ? '${top.customName} (+$extra more)'
                              : top.customName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        top.progress > 0 ? '$pct%' : top.statusMessage,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, size: 16),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      value: top.progress > 0 ? top.progress : null,
                      color: top.status == TaskStatus.converting
                          ? Colors.orange
                          : const Color(0xFFFF3B30),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

}
