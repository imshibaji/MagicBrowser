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

}
