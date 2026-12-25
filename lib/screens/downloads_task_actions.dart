import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import 'local_video_player_screen.dart';
import 'video_clip_editor_screen.dart';

/// Compact single-line icon-only action strip for completed download items.
/// Tooltips show labels on hover/long-press without inflating tile height.
class DownloadTaskActionsRow extends StatelessWidget {
  final DownloadTaskItem task;
  final DownloadManager downloadManager;
  final void Function(String path) onConvertRequested;

  const DownloadTaskActionsRow({
    super.key,
    required this.task,
    required this.downloadManager,
    required this.onConvertRequested,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          if (!task.isAudio)
            IconButton.filledTonal(
              visualDensity: VisualDensity.compact,
              tooltip: 'Play',
              icon: const Icon(Icons.play_arrow_rounded, size: 19),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => LocalVideoPlayerScreen(
                    task: task,
                    downloadManager: downloadManager,
                    onConvertRequested: () => onConvertRequested(task.outputPath),
                  ),
                ),
              ),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Share / Folder',
            icon: const Icon(Icons.share_rounded, size: 18),
            onPressed: () async {
              final msg = await downloadManager.shareOrReveal(task);
              if (!context.mounted || msg == null) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
            },
          ),
          if (!task.isAudio)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: task.savedToGallery ? 'Saved to Gallery' : 'Save to Gallery',
              icon: Icon(
                task.savedToGallery ? Icons.check_circle_rounded : Icons.photo_library_outlined,
                size: 18,
              ),
              onPressed: () async {
                final err = await downloadManager.saveToGallery(task);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(err ?? 'Saved to Gallery (Magic Browser)')),
                );
              },
            ),
          if (!task.isAudio)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Edit / Cut',
              icon: const Icon(Icons.content_cut_rounded, size: 18),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => VideoClipEditorScreen(
                    task: task,
                    downloadManager: downloadManager,
                    onConvertRequested: onConvertRequested,
                  ),
                ),
              ),
            ),
          if (!task.isAudio)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Convert',
              icon: const Icon(Icons.tune_rounded, size: 18),
              onPressed: () => onConvertRequested(task.outputPath),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Copy path',
            icon: const Icon(Icons.copy_rounded, size: 17),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: task.outputPath));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('File path copied')),
              );
            },
          ),
        ],
      ),
    );
  }
}
