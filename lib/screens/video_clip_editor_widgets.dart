import 'dart:io';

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

class _MiniBtn extends StatelessWidget {
  final String label;
  final String tooltip;
  final VoidCallback? onTap;

  const _MiniBtn({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outlineVariant, width: 0.7),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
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
  final VoidCallback onStop;
  final ValueChanged<int> onStepFrame;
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
    required this.onStop,
    required this.onStepFrame,
    required this.onPrevClip,
    required this.onNextClip,
    required this.onSplit,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxDur = totalDuration > 0 ? totalDuration : 1.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatEditorTime(position), style: const TextStyle(fontSize: 11)),
              Text(
                '$keptCount/$totalClips kept',
                style: TextStyle(fontSize: 11, color: cs.primary, fontWeight: FontWeight.w600),
              ),
              Text(formatEditorTime(totalDuration), style: const TextStyle(fontSize: 11)),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              min: 0,
              max: maxDur,
              value: position.clamp(0.0, maxDur),
              onChanged: rendering ? null : onSeek,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                tooltip: 'First',
                icon: const Icon(Icons.first_page_rounded, size: 18),
                onPressed: rendering ? null : () => onSeek(0),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                tooltip: 'Prev clip',
                icon: const Icon(Icons.skip_previous_rounded, size: 18),
                onPressed: rendering ? null : onPrevClip,
              ),
              _MiniBtn(label: '-5s', tooltip: 'Back 5s', onTap: rendering ? null : () => onSeek(position - 5)),
              _MiniBtn(label: '-2s', tooltip: 'Back 2s', onTap: rendering ? null : () => onSeek(position - 2)),
              _MiniBtn(label: '-1F', tooltip: 'Prev frame', onTap: rendering ? null : () => onStepFrame(-1)),
              IconButton.filled(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                tooltip: isPlaying ? 'Pause' : 'Play',
                icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 19),
                onPressed: rendering ? null : onTogglePlay,
              ),
              IconButton.filledTonal(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                tooltip: 'Stop',
                icon: const Icon(Icons.stop_rounded, size: 16),
                onPressed: rendering ? null : onStop,
              ),
              _MiniBtn(label: '+1F', tooltip: 'Next frame', onTap: rendering ? null : () => onStepFrame(1)),
              _MiniBtn(label: '+2s', tooltip: 'Forward 2s', onTap: rendering ? null : () => onSeek(position + 2)),
              _MiniBtn(label: '+5s', tooltip: 'Forward 5s', onTap: rendering ? null : () => onSeek(position + 5)),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                tooltip: 'Next clip',
                icon: const Icon(Icons.skip_next_rounded, size: 18),
                onPressed: rendering ? null : onNextClip,
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                tooltip: 'Last',
                icon: const Icon(Icons.last_page_rounded, size: 18),
                onPressed: rendering ? null : () => onSeek(totalDuration),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: const Size(0, 28),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: rendering ? null : onSplit,
                icon: const Icon(Icons.content_cut_rounded, size: 14),
                label: const Text('Cut', style: TextStyle(fontSize: 11.5)),
              ),
            ],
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
      height: 112,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: clips.length,
        itemBuilder: (ctx, i) {
          final clip = clips[i];
          final isActive = i == activeIndex;
          final thumb = clip.thumbnailPath;
          final hasThumb = thumb != null && thumb.isNotEmpty && File(thumb).existsSync();

          return InkWell(
            onTap: () => onTapClip(clip),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 126,
              margin: const EdgeInsets.only(right: 6, bottom: 4),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: clip.deleted
                    ? cs.errorContainer.withValues(alpha: 0.35)
                    : (isActive ? cs.primaryContainer : cs.surfaceContainerHighest),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isActive
                      ? cs.primary
                      : (clip.deleted ? Colors.redAccent : cs.outlineVariant),
                  width: isActive ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (hasThumb)
                          Opacity(
                            opacity: clip.deleted ? 0.35 : 1.0,
                            child: Image.file(File(thumb), fit: BoxFit.cover),
                          )
                        else
                          Container(
                            color: Colors.black26,
                            child: const Icon(Icons.movie_outlined, size: 22, color: Colors.white70),
                          ),
                        Positioned(
                          left: 4,
                          top: 3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '#${i + 1}',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 2,
                          top: 2,
                          child: InkWell(
                            onTap: rendering ? null : () => onToggleDelete(clip),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(
                                color: Colors.black54,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                clip.deleted
                                    ? Icons.restore_from_trash_rounded
                                    : Icons.delete_outline_rounded,
                                size: 15,
                                color: clip.deleted ? Colors.lightGreenAccent : Colors.redAccent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${formatEditorTime(clip.start)}→${formatEditorTime(clip.end)}',
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          clip.deleted ? 'Deleted' : formatEditorTime(clip.duration),
                          style: TextStyle(
                            fontSize: 9,
                            color: clip.deleted ? Colors.redAccent : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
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
