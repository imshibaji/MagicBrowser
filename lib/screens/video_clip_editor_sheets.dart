import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import '../services/video_clip_render_service.dart';

const Set<String> _videoExts = {'.mp4', '.webm', '.mkv', '.mov', '.m4v', '.avi', '.3gp'};
const Set<String> _audioExts = {'.mp3', '.m4a', '.aac', '.wav', '.ogg', '.flac'};

bool _isVideoFile(String path) {
  final l = path.toLowerCase();
  return _videoExts.any(l.endsWith);
}

bool _isAudioFile(String path) {
  final l = path.toLowerCase();
  return _audioExts.any(l.endsWith);
}

String _mimeForMedia(String path) {
  final l = path.toLowerCase();
  if (l.endsWith('.webm')) return 'video/webm';
  if (l.endsWith('.mkv')) return 'video/x-matroska';
  if (l.endsWith('.mov')) return 'video/quicktime';
  if (l.endsWith('.mp3')) return 'audio/mpeg';
  if (l.endsWith('.m4a')) return 'audio/mp4';
  if (l.endsWith('.aac')) return 'audio/aac';
  if (l.endsWith('.ogg')) return 'audio/ogg';
  if (l.endsWith('.wav')) return 'audio/wav';
  if (l.endsWith('.flac')) return 'audio/flac';
  return 'video/mp4';
}

/// Bottom sheet allowing the user to pick any downloaded video/audio or browse
/// the device gallery / media folders to load inside the Video Clip Editor.
Future<DownloadTaskItem?> showOpenVideoSheet({
  required BuildContext context,
  required DownloadManager downloadManager,
  required String? currentPath,
}) {
  return showModalBottomSheet<DownloadTaskItem>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _OpenMediaPickerSheet(
      downloadManager: downloadManager,
      currentPath: currentPath,
    ),
  );
}

class _OpenMediaPickerSheet extends StatefulWidget {
  final DownloadManager downloadManager;
  final String? currentPath;

  const _OpenMediaPickerSheet({
    required this.downloadManager,
    required this.currentPath,
  });

  @override
  State<_OpenMediaPickerSheet> createState() => _OpenMediaPickerSheetState();
}

class _OpenMediaPickerSheetState extends State<_OpenMediaPickerSheet> {
  String _filter = 'all'; // 'all', 'video', 'audio'
  bool _scanning = true;
  bool _permissionDenied = false;
  List<FileSystemEntity> _deviceFiles = [];

  @override
  void initState() {
    super.initState();
    _loadDeviceMedia();
  }

  Future<bool> _ensureMediaPermissions() async {
    if (!Platform.isAndroid && !Platform.isIOS) return true;
    if (Platform.isAndroid) {
      final v = await Permission.videos.request();
      final a = await Permission.audio.request();
      if (v.isGranted || a.isGranted) return true;
      final legacy = await Permission.storage.request();
      return legacy.isGranted;
    }
    final photos = await Permission.photos.request();
    return photos.isGranted || photos.isLimited;
  }

  Future<List<Directory>> _mediaRoots() async {
    final dirs = <Directory>[];
    if (Platform.isAndroid) {
      for (final p in const [
        '/storage/emulated/0/DCIM',
        '/storage/emulated/0/Movies',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Music',
        '/storage/emulated/0/Podcasts',
        '/storage/emulated/0/Recordings',
        '/storage/emulated/0/Audiobooks',
      ]) {
        dirs.add(Directory(p));
      }
      final ext = await getExternalStorageDirectory();
      if (ext != null) dirs.add(ext);
    } else if (Platform.isMacOS || Platform.isLinux || Platform.isWindows) {
      final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        for (final sub in const ['Movies', 'Videos', 'Music', 'Downloads']) {
          dirs.add(Directory('$home${Platform.pathSeparator}$sub'));
        }
      }
    }
    try {
      dirs.add(await getApplicationDocumentsDirectory());
    } catch (_) {}
    return dirs;
  }

  Future<void> _scanDir(Directory dir, int depth, List<File> out) async {
    if (depth > 3 || out.length >= 200) return;
    if (!await dir.exists()) return;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (out.length >= 200) break;
        if (entity is File) {
          if (_isVideoFile(entity.path) || _isAudioFile(entity.path)) {
            out.add(entity);
          }
        } else if (entity is Directory) {
          final name = entity.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? '';
          if (name.startsWith('.') || name == 'Android') continue;
          await _scanDir(entity, depth + 1, out);
        }
      }
    } catch (_) {}
  }

  Future<void> _loadDeviceMedia() async {
    setState(() {
      _scanning = true;
      _permissionDenied = false;
    });
    final granted = await _ensureMediaPermissions();
    if (!granted) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _permissionDenied = true;
      });
      return;
    }
    final found = <File>[];
    final seen = <String>{};
    final roots = await _mediaRoots();
    for (final root in roots) {
      final batch = <File>[];
      await _scanDir(root, 0, batch);
      for (final f in batch) {
        if (seen.add(f.path)) found.add(f);
      }
    }
    found.sort((a, b) {
      DateTime da = DateTime.fromMillisecondsSinceEpoch(0);
      DateTime db = DateTime.fromMillisecondsSinceEpoch(0);
      try { da = a.statSync().modified; } catch (_) {}
      try { db = b.statSync().modified; } catch (_) {}
      return db.compareTo(da);
    });
    if (!mounted) return;
    setState(() {
      _deviceFiles = found;
      _scanning = false;
    });
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  DownloadTaskItem _taskFromFile(File f) {
    final name = f.uri.pathSegments.isNotEmpty ? f.uri.pathSegments.last : 'Media';
    final size = f.existsSync() ? f.lengthSync() : 0;
    return DownloadTaskItem(
      id: 'gallery_${DateTime.now().millisecondsSinceEpoch}_${name.hashCode.abs()}',
      customName: name,
      video: DetectedVideo(
        url: 'file://${f.path}',
        title: name,
        pageUrl: '',
        streamType: StreamType.direct,
        mimeType: _mimeForMedia(f.path),
      ),
      outputPath: f.path,
      status: TaskStatus.completed,
      progress: 1.0,
      bytesDownloaded: size,
      totalBytes: size,
    );
  }

  bool _matchesFilter(String path) {
    if (_filter == 'video') return _isVideoFile(path);
    if (_filter == 'audio') return _isAudioFile(path);
    return true;
  }

  Widget _buildFilterRow() {
    return Row(
      children: [
        for (final entry in const [('all', 'All'), ('video', 'Video'), ('audio', 'Audio')])
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(entry.$2, style: const TextStyle(fontSize: 11.5)),
              selected: _filter == entry.$1,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => setState(() => _filter = entry.$1),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloads = widget.downloadManager.completedTasks
        .where((t) => _matchesFilter(t.outputPath))
        .toList();
    final gallery = _deviceFiles
        .whereType<File>()
        .where((f) => _matchesFilter(f.path))
        .toList();

    return DefaultTabController(
      length: 2,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.68,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Open Video or Audio',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh Gallery',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      onPressed: _scanning ? null : _loadDeviceMedia,
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildFilterRow(),
              ),
              const TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.perm_media_outlined, size: 18), text: 'Gallery / Device'),
                  Tab(icon: Icon(Icons.download_done_rounded, size: 18), text: 'Downloads'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _scanning
                        ? const Center(child: CircularProgressIndicator())
                        : _permissionDenied
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.folder_off_outlined, size: 40, color: Colors.grey),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Allow media permission to load videos & audio from your Gallery.',
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 12),
                                      FilledButton(
                                        onPressed: _loadDeviceMedia,
                                        child: const Text('Grant Permission'),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : gallery.isEmpty
                                ? const Center(
                                    child: Text('No matching video or audio files found on device.'),
                                  )
                                : ListView.builder(
                                    itemCount: gallery.length,
                                    itemBuilder: (_, i) {
                                      final f = gallery[i];
                                      final name = f.uri.pathSegments.last;
                                      final isAudio = _isAudioFile(f.path);
                                      final isCur = f.path == widget.currentPath;
                                      int bytes = 0;
                                      try { bytes = f.lengthSync(); } catch (_) {}
                                      return ListTile(
                                        dense: true,
                                        leading: Icon(
                                          isCur
                                              ? Icons.check_circle
                                              : (isAudio ? Icons.audiotrack_rounded : Icons.movie_outlined),
                                        ),
                                        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                        subtitle: Text(
                                          '${isAudio ? 'Audio' : 'Video'} • ${_formatSize(bytes)}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        onTap: () => Navigator.pop(context, _taskFromFile(f)),
                                      );
                                    },
                                  ),
                    downloads.isEmpty
                        ? const Center(child: Text('No matching downloaded media yet.'))
                        : ListView.builder(
                            itemCount: downloads.length,
                            itemBuilder: (_, i) {
                              final v = downloads[i];
                              final isCur = v.outputPath == widget.currentPath;
                              final isAudio = _isAudioFile(v.outputPath);
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  isCur
                                      ? Icons.check_circle
                                      : (isAudio ? Icons.audiotrack_rounded : Icons.movie_outlined),
                                ),
                                title: Text(v.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(v.sizeSummary, style: const TextStyle(fontSize: 11)),
                                onTap: () => Navigator.pop(context, v),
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

/// Bottom sheet for choosing a render resolution preset (120p – 4K).
Future<EditorRenderPreset?> showRenderPresetSheet({
  required BuildContext context,
  required EditorRenderPreset initialPreset,
  required int clipCount,
}) {
  return showModalBottomSheet<EditorRenderPreset>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      EditorRenderPreset temp = initialPreset;
      return StatefulBuilder(
        builder: (ctx, setModal) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Render Resolution (120p – 4K)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: EditorRenderPreset.all.map((p) {
                    return ChoiceChip(
                      label: Text(p.label),
                      selected: temp.id == p.id,
                      onSelected: (_) => setModal(() => temp = p),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(ctx, temp),
                    icon: const Icon(Icons.movie_creation_outlined),
                    label: Text('Render $clipCount Clip(s) as ${temp.label}'),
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
