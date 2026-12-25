import 'package:flutter/material.dart';

import '../services/video_clip_render_service.dart';

String formatEditorTime(double seconds) {
  final clamped = seconds.clamp(0.0, double.infinity);
  final totalSec = clamped.floor();
  final tenths = ((clamped - totalSec) * 10).floor();
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  final mm = m.toString().padLeft(2, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss.$tenths' : '$mm:$ss.$tenths';
}

class ClipEditorTransportBar extends StatelessWidget {
  final bool isPlaying;
  final bool rendering;
  final double position;
  final double totalDuration;
  final int keptCount;
  final int totalClips;
  final ValueChanged<double> onSeek;
  final VoidCallback onTogglePlay;
  final VoidCallback onPrevClip;
  final VoidCallback onNextClip;
  final VoidCallback onSplit;

  const ClipEditorTransportBar({
    super.key,
    required this.isPlaying,
    required this.rendering,
    required this.position,
    required this.totalDuration,
    required this.keptCount,
    required this.totalClips,
    required this.onSeek,
    required this.onTogglePlay,
    required this.onPrevClip,
    required this.onNextClip,
    required this.onSplit,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxDur = totalDuration > 0 ? totalDuration : 1.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatEditorTime(position), style: const TextStyle(fontSize: 12)),
              Text(
                '$keptCount/$totalClips clips kept',
                style: TextStyle(fontSize: 12, color: cs.primary, fontWeight: FontWeight.w600),
              ),
              Text(formatEditorTime(totalDuration), style: const TextStyle(fontSize: 12)),
            ],
          ),
          Slider(
            min: 0,
            max: maxDur,
            value: position.clamp(0.0, maxDur),
            onChanged: rendering ? null : onSeek,
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'First (0:00)',
                  icon: const Icon(Icons.first_page_rounded),
                  onPressed: () => onSeek(0),
                ),
                IconButton(
                  tooltip: 'Previous clip',
                  icon: const Icon(Icons.skip_previous_rounded),
                  onPressed: onPrevClip,
                ),
                ActionChip(label: const Text('-5s'), onPressed: () => onSeek(position - 5)),
                const SizedBox(width: 4),
                ActionChip(label: const Text('-2s'), onPressed: () => onSeek(position - 2)),
                IconButton.filled(
                  tooltip: isPlaying ? 'Pause' : 'Play',
                  icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  onPressed: onTogglePlay,
                ),
                ActionChip(label: const Text('+2s'), onPressed: () => onSeek(position + 2)),
                const SizedBox(width: 4),
                ActionChip(label: const Text('+5s'), onPressed: () => onSeek(position + 5)),
                IconButton(
                  tooltip: 'Next clip',
                  icon: const Icon(Icons.skip_next_rounded),
                  onPressed: onNextClip,
                ),
                IconButton(
                  tooltip: 'Last (end)',
                  icon: const Icon(Icons.last_page_rounded),
                  onPressed: () => onSeek(totalDuration),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: rendering ? null : onSplit,
              icon: const Icon(Icons.content_cut_rounded, size: 18),
              label: const Text('Cut at Playhead'),
            ),
          ),
        ],
      ),
    );
  }
}

class ClipCardsStrip extends StatelessWidget {
  final List<ClipSegment> clips;
  final int activeIndex;
  final bool rendering;
  final ValueChanged<ClipSegment> onTapClip;
  final ValueChanged<ClipSegment> onToggleDelete;

  const ClipCardsStrip({
    super.key,
    required this.clips,
    required this.activeIndex,
    required this.rendering,
    required this.onTapClip,
    required this.onToggleDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 92,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: clips.length,
        itemBuilder: (ctx, i) {
          final clip = clips[i];
          final isActive = i == activeIndex;
          return InkWell(
            onTap: () => onTapClip(clip),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 142,
              margin: const EdgeInsets.only(right: 8, bottom: 4),
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              decoration: BoxDecoration(
                color: clip.deleted
                    ? cs.errorContainer.withValues(alpha: 0.35)
                    : (isActive ? cs.primaryContainer : cs.surfaceContainerHighest),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive
                      ? cs.primary
                      : (clip.deleted ? Colors.redAccent : cs.outlineVariant),
                  width: isActive ? 1.8 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Clip #${i + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          decoration: clip.deleted ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        tooltip: clip.deleted ? 'Restore clip' : 'Delete clip',
                        icon: Icon(
                          clip.deleted
                              ? Icons.restore_from_trash_rounded
                              : Icons.delete_outline_rounded,
                          size: 18,
                          color: clip.deleted ? cs.primary : Colors.redAccent,
                        ),
                        onPressed: rendering ? null : () => onToggleDelete(clip),
                      ),
                    ],
                  ),
                  Text(
                    '${formatEditorTime(clip.start)} → ${formatEditorTime(clip.end)}',
                    style: const TextStyle(fontSize: 10.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    clip.deleted ? 'Deleted' : 'Len: ${formatEditorTime(clip.duration)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: clip.deleted ? Colors.redAccent : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
