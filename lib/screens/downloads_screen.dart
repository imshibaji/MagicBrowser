import 'package:flutter/material.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';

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
                  'No downloaded videos yet.\nOpen a webpage in the Browser tab, tap Download, choose your filename and resolution (144p–4K).',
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
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: () =>
                                  onConvertRequested(task.outputPath),
                              icon: const Icon(Icons.tune, size: 18),
                              label: const Text('Re-convert'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final err =
                                    await downloadManager.saveToGallery(task);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      err ?? 'Saved to Gallery (VidBrowser Pro)',
                                    ),
                                  ),
                                );
                              },
                              icon: Icon(
                                task.savedToGallery
                                    ? Icons.check_circle
                                    : Icons.photo_library_outlined,
                                size: 18,
                              ),
                              label: Text(
                                task.savedToGallery ? 'Saved' : 'Gallery',
                              ),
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
