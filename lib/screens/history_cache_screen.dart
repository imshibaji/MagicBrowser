import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../services/browser_storage_service.dart';

class _StorageBucket {
  final String label;
  final String subtitle;
  final int bytes;
  final int itemCount;
  final IconData icon;
  final VoidCallback? onClear;

  const _StorageBucket({
    required this.label,
    required this.subtitle,
    required this.bytes,
    required this.itemCount,
    required this.icon,
    this.onClear,
  });
}

/// Shows browsed history and a live breakdown of local cache/storage files
/// with single-item deletion and per-category / full cleanup actions.
class HistoryCacheScreen extends StatefulWidget {
  final void Function(String url)? onOpenUrl;
  final VoidCallback? onDataCleared;

  const HistoryCacheScreen({
    super.key,
    this.onOpenUrl,
    this.onDataCleared,
  });

  @override
  State<HistoryCacheScreen> createState() => _HistoryCacheScreenState();
}

class _HistoryCacheScreenState extends State<HistoryCacheScreen> {
  final BrowserStorageService _storage = BrowserStorageService();

  bool _loading = true;
  List<BookmarkItem> _history = [];
  List<BookmarkItem> _bookmarks = [];

  int _downloadsBytes = 0;
  int _downloadsCount = 0;
  int _updatesBytes = 0;
  int _updatesCount = 0;
  int _historyBytes = 0;
  int _bookmarksBytes = 0;
  int _sessionBytes = 0;
  int _tempCacheBytes = 0;
  int _tempCacheCount = 0;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<(int, int)> _dirStats(Directory dir) async {
    if (!await dir.exists()) return (0, 0);
    int bytes = 0;
    int count = 0;
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            bytes += await entity.length();
            count += 1;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return (bytes, count);
  }

  Future<int> _fileSize(File file) async {
    try {
      if (await file.exists()) return await file.length();
    } catch (_) {}
    return 0;
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    final history = await _storage.loadHistory();
    final bookmarks = await _storage.loadBookmarks();

    final docs = await getApplicationDocumentsDirectory();
    final temp = await getTemporaryDirectory();

    final downloadsStats = await _dirStats(Directory('${docs.path}/MagicBrowser/Downloads'));
    final updatesStats = await _dirStats(Directory('${docs.path}/MagicBrowser/Updates'));
    final tempStats = await _dirStats(temp);

    final historyBytes = await _fileSize(File('${docs.path}/vidbrowser_history.json'));
    final bookmarksBytes = await _fileSize(File('${docs.path}/vidbrowser_bookmarks.json'));
    final sessionBytes = await _fileSize(File('${docs.path}/magic_browser_session.json'));

    if (!mounted) return;
    setState(() {
      _history = history;
      _bookmarks = bookmarks;
      _downloadsBytes = downloadsStats.$1;
      _downloadsCount = downloadsStats.$2;
      _updatesBytes = updatesStats.$1;
      _updatesCount = updatesStats.$2;
      _tempCacheBytes = tempStats.$1;
      _tempCacheCount = tempStats.$2;
      _historyBytes = historyBytes;
      _bookmarksBytes = bookmarksBytes;
      _sessionBytes = sessionBytes;
      _loading = false;
    });
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatTime(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  Future<void> _deleteHistoryAt(int index) async {
    final updated = List<BookmarkItem>.from(_history)..removeAt(index);
    await _storage.saveHistory(updated);
    await _loadAll();
  }

  Future<void> _clearHistory() async {
    await _storage.saveHistory([]);
    widget.onDataCleared?.call();
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Browse history cleared')),
    );
  }

  Future<void> _clearWebCacheAndCookies() async {
    await CookieManager.instance().deleteAllCookies();
    await InAppWebViewController.clearAllCache();
    try {
      final temp = await getTemporaryDirectory();
      if (await temp.exists()) {
        await for (final entity in temp.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
    widget.onDataCleared?.call();
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Web cache, temp files, and cookies cleared')),
    );
  }

  Future<void> _clearUpdatesCache() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/MagicBrowser/Updates');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Cached update installers cleared')),
    );
  }

  Future<void> _clearSavedSession() async {
    final docs = await getApplicationDocumentsDirectory();
    final f = File('${docs.path}/magic_browser_session.json');
    if (await f.exists()) await f.delete();
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved tab session cleared')),
    );
  }

  Future<void> _clearAllCacheAndHistory() async {
    await _storage.saveHistory([]);
    await CookieManager.instance().deleteAllCookies();
    await InAppWebViewController.clearAllCache();
    try {
      final temp = await getTemporaryDirectory();
      if (await temp.exists()) {
        await for (final entity in temp.list(followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}
    widget.onDataCleared?.call();
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cleared history, cookies, and cache (downloads preserved)'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalCacheBytes =
        _tempCacheBytes + _updatesBytes + _historyBytes + _bookmarksBytes + _sessionBytes;

    final buckets = <_StorageBucket>[
      _StorageBucket(
        label: 'Web & Temp Cache',
        subtitle: '$_tempCacheCount cached item(s) • Cookies & WebView cache',
        bytes: _tempCacheBytes,
        itemCount: _tempCacheCount,
        icon: Icons.cached_outlined,
        onClear: _clearWebCacheAndCookies,
      ),
      _StorageBucket(
        label: 'Browse History',
        subtitle: '${_history.length} visited page(s)',
        bytes: _historyBytes,
        itemCount: _history.length,
        icon: Icons.history,
        onClear: _clearHistory,
      ),
      _StorageBucket(
        label: 'Saved Tab Session',
        subtitle: 'Normal tabs restored on restart',
        bytes: _sessionBytes,
        itemCount: _sessionBytes > 0 ? 1 : 0,
        icon: Icons.tab_outlined,
        onClear: _clearSavedSession,
      ),
      _StorageBucket(
        label: 'Update Installers',
        subtitle: '$_updatesCount cached installer file(s) in MagicBrowser/Updates',
        bytes: _updatesBytes,
        itemCount: _updatesCount,
        icon: Icons.system_update_alt,
        onClear: _clearUpdatesCache,
      ),
      _StorageBucket(
        label: 'Bookmarks',
        subtitle: '${_bookmarks.length} saved bookmark(s) (preserved)',
        bytes: _bookmarksBytes,
        itemCount: _bookmarks.length,
        icon: Icons.bookmark_outline,
      ),
      _StorageBucket(
        label: 'Downloaded & Converted Videos',
        subtitle: '$_downloadsCount file(s) in MagicBrowser/Downloads (preserved)',
        bytes: _downloadsBytes,
        itemCount: _downloadsCount,
        icon: Icons.video_library_outlined,
      ),
    ];

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Browse History & Cache'),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadAll,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.history), text: 'History'),
              Tab(icon: Icon(Icons.storage_outlined), text: 'Cache & Storage'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                top: false,
                child: TabBarView(
                  children: [
                    // Tab 1: Browse History
                    Column(
                      children: [
                        if (_history.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                            child: Row(
                              children: [
                                Text(
                                  '${_history.length} item(s) • ${_formatBytes(_historyBytes)}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: _clearHistory,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: Colors.redAccent,
                                  ),
                                  label: const Text(
                                    'Clear History',
                                    style: TextStyle(color: Colors.redAccent),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: _history.isEmpty
                              ? const Center(
                                  child: Text('No browsing history recorded yet.'),
                                )
                              : ListView.separated(
                                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                                  itemCount: _history.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(height: 6),
                                  itemBuilder: (_, idx) {
                                    final item = _history[idx];
                                    return Card(
                                      margin: EdgeInsets.zero,
                                      child: ListTile(
                                        leading: const Icon(Icons.public, size: 20),
                                        title: Text(
                                          item.title.isEmpty
                                              ? item.url
                                              : item.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        subtitle: Text(
                                          '${item.url}\n${_formatTime(item.createdAt)}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        isThreeLine: true,
                                        trailing: IconButton(
                                          tooltip: 'Remove item',
                                          icon: const Icon(Icons.close, size: 18),
                                          onPressed: () => _deleteHistoryAt(idx),
                                        ),
                                        onTap: widget.onOpenUrl == null
                                            ? null
                                            : () {
                                                widget.onOpenUrl!(item.url);
                                                Navigator.of(context).pop();
                                              },
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                    // Tab 2: Cache & Storage Details
                    ListView(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                      children: [
                        Card(
                          color: Theme.of(context)
                              .colorScheme
                              .primaryContainer
                              .withValues(alpha: 0.45),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                const Icon(Icons.pie_chart_outline, size: 28),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Cache & Browser Data: ${_formatBytes(totalCacheBytes)}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        'Videos folder (preserved): ${_formatBytes(_downloadsBytes)}',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ...buckets.map(
                          (b) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: Icon(b.icon),
                              title: Text(b.label),
                              subtitle: Text(
                                '${b.subtitle}\nSize: ${_formatBytes(b.bytes)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              isThreeLine: true,
                              trailing: b.onClear == null
                                  ? const Icon(
                                      Icons.lock_outline,
                                      size: 18,
                                      color: Colors.grey,
                                    )
                                  : TextButton(
                                      onPressed: b.onClear,
                                      child: const Text('Clear'),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.redAccent,
                            ),
                            onPressed: _clearAllCacheAndHistory,
                            icon: const Icon(Icons.delete_sweep),
                            label: const Text(
                              'Clear All History, Cookies & Cache',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
