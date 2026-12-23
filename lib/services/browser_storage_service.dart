import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class BookmarkItem {
  final String title;
  final String url;
  final DateTime createdAt;

  BookmarkItem({
    required this.title,
    required this.url,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'title': title,
        'url': url,
        'createdAt': createdAt.toIso8601String(),
      };

  factory BookmarkItem.fromJson(Map<String, dynamic> json) => BookmarkItem(
        title: json['title']?.toString() ?? 'Untitled',
        url: json['url']?.toString() ?? '',
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      );
}


class SavedTabItem {
  final String id;
  final String url;
  final String title;
  final String? groupName;

  const SavedTabItem({
    required this.id,
    required this.url,
    required this.title,
    this.groupName,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'title': title,
        if (groupName != null && groupName!.isNotEmpty) 'groupName': groupName,
      };

  factory SavedTabItem.fromJson(Map<String, dynamic> json) => SavedTabItem(
        id: json['id']?.toString() ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        url: json['url']?.toString() ?? 'magic://newtab',
        title: json['title']?.toString() ?? 'New tab',
        groupName: json['groupName']?.toString(),
      );
}

class SavedTabSession {
  final List<SavedTabItem> tabs;
  final int activeIndex;

  const SavedTabSession({
    required this.tabs,
    required this.activeIndex,
  });
}

class BrowserStorageService {
  Future<File> _file(String name) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$name');
  }

  Future<List<BookmarkItem>> loadBookmarks() async {
    try {
      final f = await _file('vidbrowser_bookmarks.json');
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      return list
          .map((e) => BookmarkItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBookmarks(List<BookmarkItem> items) async {
    final f = await _file('vidbrowser_bookmarks.json');
    await f.writeAsString(jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<List<BookmarkItem>> loadHistory() async {
    try {
      final f = await _file('vidbrowser_history.json');
      if (!await f.exists()) return [];
      final list = jsonDecode(await f.readAsString()) as List<dynamic>;
      return list
          .map((e) => BookmarkItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveHistory(List<BookmarkItem> items) async {
    final f = await _file('vidbrowser_history.json');
    final capped = items.take(100).toList();
    await f.writeAsString(jsonEncode(capped.map((e) => e.toJson()).toList()));
  }

  Future<SavedTabSession?> loadOpenTabs() async {
    try {
      final f = await _file('magic_browser_session.json');
      if (!await f.exists()) return null;
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final rawList = map['tabs'] as List<dynamic>? ?? [];
      final tabs = rawList
          .whereType<Map<String, dynamic>>()
          .map(SavedTabItem.fromJson)
          .toList();
      if (tabs.isEmpty) return null;
      final rawIdx = (map['activeIndex'] as num?)?.toInt() ?? 0;
      final clampedIdx = rawIdx.clamp(0, tabs.length - 1);
      return SavedTabSession(tabs: tabs, activeIndex: clampedIdx);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveOpenTabs(
    List<SavedTabItem> normalTabs,
    int activeNormalIndex,
  ) async {
    try {
      final f = await _file('magic_browser_session.json');
      await f.writeAsString(
        jsonEncode({
          'activeIndex': activeNormalIndex,
          'tabs': normalTabs.map((e) => e.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }
}
