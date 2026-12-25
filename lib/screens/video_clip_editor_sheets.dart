import 'dart:io';

import 'package:flutter/material.dart';

import '../models/video_models.dart';
import '../services/download_manager.dart';
import '../services/video_clip_render_service.dart';

/// Bottom sheet allowing the user to pick any completed video download
/// or paste a local file path to load inside the Video Clip Editor.
Future<DownloadTaskItem?> showOpenVideoSheet({
  required BuildContext context,
  required DownloadManager downloadManager,
  required String? currentPath,
}) async {
  final pathCtrl = TextEditingController();
  final videos = downloadManager.completedTasks.where((t) => !t.isAudio).toList();
  try {
    return await showModalBottomSheet<DownloadTaskItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Open Video in Editor',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              if (videos.isNotEmpty)
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: videos.length,
                    itemBuilder: (_, i) {
                      final v = videos[i];
                      final isCur = v.outputPath == currentPath;
                      return ListTile(
                        dense: true,
                        leading: Icon(isCur ? Icons.check_circle : Icons.movie_outlined),
                        title: Text(v.displayLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(v.sizeSummary, style: const TextStyle(fontSize: 11)),
                        onTap: () => Navigator.pop(ctx, v),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: pathCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Or paste local video path',
                        hintText: '/path/to/video.mp4',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final raw = pathCtrl.text.trim();
                      if (raw.isEmpty) return;
                      final f = File(raw);
                      final name = f.uri.pathSegments.isNotEmpty ? f.uri.pathSegments.last : 'Video';
                      Navigator.pop(
                        ctx,
                        DownloadTaskItem(
                          id: 'local_${DateTime.now().millisecondsSinceEpoch}',
                          customName: name,
                          video: DetectedVideo(
                            url: 'file://$raw',
                            title: name,
                            pageUrl: '',
                            streamType: StreamType.direct,
                            mimeType: 'video/mp4',
                          ),
                          outputPath: raw,
                          status: TaskStatus.completed,
                          progress: 1.0,
                        ),
                      );
                    },
                    child: const Text('Load'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  } finally {
    pathCtrl.dispose();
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
