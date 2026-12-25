import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import 'local_video_player_screen.dart';
import 'video_clip_editor_screen.dart';

class DownloadsScreen extends StatefulWidget {
  final DownloadManager downloadManager;
  final void Function(String filePath) onConvertRequested;

  const DownloadsScreen({
    super.key,
    required this.downloadManager,
    required this.onConvertRequested,
  });

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCategory = 'All';
  String _query = '';

  DownloadManager get downloadManager => widget.downloadManager;
  void Function(String filePath) get onConvertRequested =>
      widget.onConvertRequested;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _showPasteLinkDialog(BuildContext context) {
    final urlCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Download from Link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Direct Video / Audio / HLS URL', hintText: 'https://example.com/video.mp4', border: OutlineInputBorder(), isDense: true),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'File name (optional)', border: OutlineInputBorder(), isDense: true),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: () {
              final raw = urlCtrl.text.trim();
              if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
                return;
              }
              final lower = raw.toLowerCase();
              if (lower.contains('youtube.com') || lower.contains('youtu.be')) {
                Navigator.pop(dialogCtx);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('YouTube & DRM downloads are not supported.')));
                return;
              }
              final st = lower.contains('.m3u8')
                  ? StreamType.hls
                  : (lower.contains('.mpd') ? StreamType.dash : StreamType.direct);
              final isAud = RegExp(r'\.(mp3|m4a|aac|ogg|wav|flac)(\?|$)').hasMatch(lower);
              final name = nameCtrl.text.trim().isNotEmpty
                  ? nameCtrl.text.trim()
                  : 'Downloaded_Media';
              downloadManager.enqueueDownload(
                DetectedVideo(
                  url: raw,
                  title: name,
                  pageUrl: raw,
                  streamType: st,
                  mimeType: isAud ? 'audio/mpeg' : 'video/mp4',
                ),
                customName: name,
              );
              Navigator.pop(dialogCtx);
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Download'),
          ),
        ],
      ),
    );
  }

  void _showUpdateUrlDialog(BuildContext context, DownloadTaskItem task) {
    final controller = TextEditingController(text: task.video.url);
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Update Download Link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste a fresh URL for this file to resume from the saved bytes.',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'New Direct URL',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final url = controller.text.trim();
              Navigator.pop(dialogCtx);
              downloadManager.updateTaskUrl(task, url);
            },
            child: const Text('Update & Resume'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        actions: [
          IconButton(
            tooltip: 'Paste direct link',
            icon: const Icon(Icons.add_link_rounded),
            onPressed: () => _showPasteLinkDialog(context),
          ),
          PopupMenuButton<String>(
            tooltip: 'Queue Options',
            onSelected: (value) {
              if (value == 'clear_finished') {
                downloadManager.clearFinished();
              } else if (value.startsWith('max_')) {
                final n = int.tryParse(value.substring(4)) ?? 2;
                downloadManager.setMaxConcurrentDownloads(n);
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'max_1',
                checked: downloadManager.maxConcurrentDownloads == 1,
                child: const Text('Max 1 parallel download'),
              ),
              CheckedPopupMenuItem(
                value: 'max_2',
                checked: downloadManager.maxConcurrentDownloads == 2,
                child: const Text('Max 2 parallel downloads'),
              ),
              CheckedPopupMenuItem(
                value: 'max_3',
                checked: downloadManager.maxConcurrentDownloads == 3,
                child: const Text('Max 3 parallel downloads'),
              ),
              CheckedPopupMenuItem(
                value: 'max_4',
                checked: downloadManager.maxConcurrentDownloads == 4,
                child: const Text('Max 4 parallel downloads'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'clear_finished',
                child: Text('Clear completed / cancelled'),
              ),
            ],
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: downloadManager,
        builder: (context, _) {
          final tasks = downloadManager.tasks;
          if (tasks.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No downloaded media yet.\nPlay a video or audio on any webpage, tap the red Download button, choose your filename and resolution (144p–4K).',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          const categories = ['All', 'Videos', 'Audio', 'Files'];
          final q = _query.trim().toLowerCase();
          final filteredTasks = tasks.where((t) {
            final catMatch = _selectedCategory == 'All' ||
                t.categoryFolder == _selectedCategory;
            final queryMatch = q.isEmpty ||
                t.customName.toLowerCase().contains(q) ||
                t.video.title.toLowerCase().contains(q);
            return catMatch && queryMatch;
          }).toList();

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Search downloads...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                          ),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: categories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final cat = categories[i];
                    final count = cat == 'All'
                        ? tasks.length
                        : tasks.where((t) => t.categoryFolder == cat).length;
                    return ChoiceChip(
                      label: Text('$cat ($count)'),
                      selected: _selectedCategory == cat,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = cat),
                    );
                  },
                ),
              ),
              Expanded(
                child: filteredTasks.isEmpty
                    ? const Center(
                        child: Text('No downloads match your search/filter.'),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: filteredTasks.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final task = filteredTasks[index];
              final isQueued = task.status == TaskStatus.queued;
              final isRunning = task.status == TaskStatus.running;
              final isPaused = task.status == TaskStatus.paused;
              final isConverting = task.status == TaskStatus.converting;
              final isActive = isRunning || isConverting || isQueued;
              final isFailedOrCancelled = task.status == TaskStatus.failed ||
                  task.status == TaskStatus.cancelled;
              final isDone = task.status == TaskStatus.completed;

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 72,
                              height: 48,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Container(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: _buildTaskThumbnail(context, task),
                                  ),
                                  if ((task.video.durationSeconds ?? 0) > 0)
                                    Positioned(
                                      bottom: 2,
                                      right: 2,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black
                                              .withValues(alpha: 0.78),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          task.video.durationLabel,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              task.displayLabel,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              task.sizeSummary,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onPrimaryContainer,
                              ),
                            ),
                          ),
                          if (isRunning || isQueued)
                            IconButton(
                              tooltip: 'Pause',
                              icon: const Icon(Icons.pause_rounded, size: 21),
                              onPressed: () => downloadManager.pauseTask(task),
                            ),
                          if (isPaused)
                            IconButton(
                              tooltip: 'Resume',
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 21,
                              ),
                              onPressed: () => downloadManager.resumeTask(task),
                            ),
                          IconButton(
                            tooltip: isActive ? 'Cancel' : 'Delete',
                            icon: Icon(
                              isActive ? Icons.close : Icons.delete_outline,
                              size: 20,
                            ),
                            onPressed: () {
                              if (isActive) {
                                downloadManager.cancelTask(task);
                              } else {
                                downloadManager.deleteTask(task);
                              }
                            },
                          ),
                        ],
                      ),
                      Text(
                        '${task.categoryFolder} • ${task.video.typeBadge}${(task.video.durationSeconds ?? 0) > 0 ? ' • ${task.video.durationLabel}' : ''} • ${task.statusMessage}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      if (isDone) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Local: ${task.outputPath}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                      if (isRunning || isConverting || isPaused) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: task.progress > 0 ? task.progress : null,
                          color: isConverting
                              ? Colors.orange
                              : (isPaused ? Colors.grey : null),
                        ),
                      ],
                      if (isPaused || isFailedOrCancelled) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (isPaused)
                              FilledButton.tonalIcon(
                                onPressed: () =>
                                    downloadManager.resumeTask(task),
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                ),
                                label: const Text('Resume'),
                              ),
                            if (isFailedOrCancelled)
                              FilledButton.tonalIcon(
                                onPressed: () =>
                                    downloadManager.retryTask(task),
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 18,
                                ),
                                label: const Text('Retry'),
                              ),
                            if (!task.video.isDrmProtected)
                              OutlinedButton.icon(
                                onPressed: () =>
                                    _showUpdateUrlDialog(context, task),
                                icon: const Icon(Icons.link_rounded, size: 18),
                                label: const Text('Update URL'),
                              ),
                          ],
                        ),
                      ],
                      if (isDone) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (!task.isAudio)
                              FilledButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => LocalVideoPlayerScreen(
                                        task: task,
                                        downloadManager: downloadManager,
                                        onConvertRequested: () =>
                                            onConvertRequested(task.outputPath),
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 19,
                                ),
                                label: const Text('Play'),
                              ),
                            FilledButton.tonalIcon(
                              onPressed: () async {
                                final msg =
                                    await downloadManager.shareOrReveal(task);
                                if (!context.mounted || msg == null) return;
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(SnackBar(content: Text(msg)));
                              },
                              icon: const Icon(Icons.share, size: 17),
                              label: const Text('Share / Folder'),
                            ),
                            if (!task.isAudio)
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final err =
                                      await downloadManager.saveToGallery(task);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        err ?? 'Saved to Gallery (Magic Browser)',
                                      ),
                                    ),
                                  );
                                },
                                icon: Icon(
                                  task.savedToGallery
                                      ? Icons.check_circle
                                      : Icons.photo_library_outlined,
                                  size: 17,
                                ),
                                label: Text(
                                  task.savedToGallery ? 'Saved' : 'Gallery',
                                ),
                              ),
                            if (!task.isAudio) ...[
                              OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => VideoClipEditorScreen(task: task, downloadManager: downloadManager, onConvertRequested: onConvertRequested))),
                                icon: const Icon(Icons.content_cut_rounded, size: 17),
                                label: const Text('Edit'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => onConvertRequested(task.outputPath),
                                icon: const Icon(Icons.tune, size: 17),
                                label: const Text('Convert'),
                              ),
                            ],
                            IconButton(
                              tooltip: 'Copy path',
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: task.outputPath),
                                );
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('File path copied'),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTaskThumbnail(BuildContext context, DownloadTaskItem task) {
    final fallback = Icon(
      task.isAudio ? Icons.audiotrack_rounded : Icons.movie_outlined,
      size: 22,
      color: Theme.of(context).colorScheme.primary,
    );
    final localThumb = task.thumbnailPath;
    if (localThumb != null && localThumb.isNotEmpty) {
      final f = File(localThumb);
      if (f.existsSync()) {
        return Image.file(
          f,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        );
      }
    }
    final poster = task.video.posterUrl;
    if (poster != null && poster.isNotEmpty && poster.startsWith('http')) {
      return Image.network(
        poster,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      );
    }
    return fallback;
  }
}
