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
}
