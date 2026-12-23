import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import 'local_video_player_screen.dart';

class DownloadsScreen extends StatelessWidget {
  final DownloadManager downloadManager;
  final void Function(String filePath) onConvertRequested;

  const DownloadsScreen({
    super.key,
    required this.downloadManager,
    required this.onConvertRequested,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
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
                  'No downloaded videos yet.\nPlay a video on any webpage, tap the red Download button, choose your filename and resolution (144p–4K).',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: tasks.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final task = tasks[index];
              final isActive = task.status == TaskStatus.running ||
                  task.status == TaskStatus.converting;
              final isDone = task.status == TaskStatus.completed;

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              task.displayLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 15,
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
                        '${task.video.typeBadge} • ${task.statusMessage}',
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
                      if (isActive) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: task.progress > 0 ? task.progress : null,
                          color: task.status == TaskStatus.converting
                              ? Colors.orange
                              : null,
                        ),
                      ],
                      if (isDone) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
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
                              icon: const Icon(Icons.play_arrow_rounded, size: 19),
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
                            OutlinedButton.icon(
                              onPressed: () =>
                                  onConvertRequested(task.outputPath),
                              icon: const Icon(Icons.tune, size: 17),
                              label: const Text('Convert'),
                            ),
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
          );
        },
      ),
    );
  }
}
