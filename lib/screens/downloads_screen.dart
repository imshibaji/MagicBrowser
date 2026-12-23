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
                  'No downloaded media yet.\nPlay a video or audio on any webpage, tap the red Download button, choose your filename and resolution (144p–4K).',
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
              final isRunning = task.status == TaskStatus.running;
              final isPaused = task.status == TaskStatus.paused;
              final isConverting = task.status == TaskStatus.converting;
              final isActive = isRunning || isConverting;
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
                        children: [
                          Icon(
                            task.isAudio
                                ? Icons.audiotrack_rounded
                                : Icons.video_file_outlined,
                            size: 20,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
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
                          if (isRunning)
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
                      if (isActive || isPaused) ...[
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
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('Retry'),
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
                            if (!task.isAudio)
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
