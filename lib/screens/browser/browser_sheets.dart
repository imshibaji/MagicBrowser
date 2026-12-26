part of '../browser_screen.dart';

extension _BrowserSheetsExt on _BrowserScreenState {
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
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (t.isVideoPlaying)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.volume_up_rounded,
                              size: 18,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _closeTab(idx);
                          },
                        ),
                      ],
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
