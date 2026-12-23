part of '../browser_screen.dart';

extension _BrowserDownloadsSheetExt on _BrowserScreenState {
  void _showDetectedVideosSheet() {
    _activeTab.controller?.evaluateJavascript(
      source: 'if (window.__vidBrowserScanNow) window.__vidBrowserScanNow();',
    );
    final list = _activeTab.detectedVideos.values.toList().reversed.toList();
    final groupedClips = <String, List<DetectedVideo>>{};
    for (final v in list) {
      if (v.isDrmProtected || v.isAudio) continue;
      final key = _normalizeGroupTitle(v.title);
      groupedClips.putIfAbsent(key, () => []).add(v);
    }
    final multiPartGroups = groupedClips.entries
        .where((e) => e.value.length >= 2)
        .toList();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: DraggableScrollableSheet(
        initialChildSize: 0.62,
        minChildSize: 0.35,
        maxChildSize: 0.9,
        expand: false,
        builder: (_, scrollController) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Detected Streams (${list.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        _rebuild(() => _activeTab.clearDetected());
                        Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: const Text('Clear'),
                    ),
                  ],
                ),
                const Text(
                  'Tracks direct MP4/WebM/MP3/M4A and non-DRM HLS (.m3u8) / DASH (.mpd) streams. DRM-protected streams are skipped.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_activeTab.hasDrmProtectedVideo) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock, size: 18, color: Colors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Protected (DRM) video detected'
                            '${_activeTab.drmVideoTitle != null ? ': ${_activeTab.drmVideoTitle}' : ''}. '
                            'It plays in the browser but cannot be downloaded as a plain file — '
                            'use the provider\'s official offline/download option if available.',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (multiPartGroups.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  ...multiPartGroups.map((entry) {
                    final clips = entry.value.reversed.toList();
                    final totalSec = clips.fold<double>(
                      0,
                      (sum, c) => sum + (c.durationSeconds ?? 0),
                    );
                    final knownDurCount =
                        clips.where((c) => (c.durationSeconds ?? 0) > 0).length;
                    final durText = totalSec > 0
                        ? ' • Total ${DetectedVideo(url: '', title: '', pageUrl: '', streamType: StreamType.direct, durationSeconds: totalSec).durationLabel}${knownDurCount < clips.length ? '+' : ''}'
                        : ' • Auto-merge total length';
                    final groupLabel = clips.first.title;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .primaryContainer
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.playlist_play_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${clips.length} clips matched$durText',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    groupLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                widget.downloadManager.mergeMultipleVideos(
                                  clips: clips,
                                  customName: groupLabel,
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Merging ${clips.length} clips in background',
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.merge_type, size: 18),
                              label: const Text('Merge All'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: list.isEmpty
                      ? const Center(
                          child: Text(
                            'No downloadable video stream detected yet.\nPlay a video on the page to track it.',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.separated(
                          controller: scrollController,
                          itemCount: list.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, index) {
                            final v = list[index];
                            final badgeText = v.isAudio
                                ? 'AUD'
                                : v.streamType == StreamType.direct
                                    ? v.fileExtensionHint.toUpperCase()
                                    : v.streamType == StreamType.hls
                                        ? 'HLS'
                                        : 'MPD';
                            final hasPoster =
                                v.posterUrl != null && v.posterUrl!.isNotEmpty;
                            final hasDuration = (v.durationSeconds ?? 0) > 0;
                            final cs = Theme.of(context).colorScheme;

                            return Card(
                              clipBehavior: Clip.antiAlias,
                              elevation: 1,
                              margin: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: cs.outlineVariant.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        // Thumbnail tile with format + duration overlay
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          child: SizedBox(
                                            width: 118,
                                            height: 70,
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                Container(
                                                  color: cs
                                                      .surfaceContainerHighest,
                                                  child: hasPoster
                                                      ? _buildDetectedPoster(
                                                          v,
                                                          cs,
                                                        )
                                                      : Icon(
                                                          v.isAudio
                                                              ? Icons
                                                                  .audiotrack_rounded
                                                              : Icons
                                                                  .movie_outlined,
                                                          size: 30,
                                                          color: cs.primary,
                                                        ),
                                                ),
                                                Positioned(
                                                  top: 5,
                                                  left: 5,
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withValues(
                                                              alpha: 0.72),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              6),
                                                    ),
                                                    child: Text(
                                                      badgeText,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                if (hasDuration)
                                                  Positioned(
                                                    bottom: 5,
                                                    right: 5,
                                                    child: Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.78),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(6),
                                                      ),
                                                      child: Text(
                                                        v.durationLabel,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        // Title + metadata chips
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                v.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 14,
                                                  height: 1.25,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: [
                                                  _streamMetaChip(
                                                    context,
                                                    Icons.hd_outlined,
                                                    v.isAudio
                                                        ? 'Audio'
                                                        : (v.height != null &&
                                                                v.height! > 0
                                                            ? '${v.height}p'
                                                            : 'Auto'),
                                                  ),
                                                  _streamMetaChip(
                                                    context,
                                                    Icons.data_usage_outlined,
                                                    v.sourceSizeLabel,
                                                  ),
                                                  if (hasDuration)
                                                    _streamMetaChip(
                                                      context,
                                                      Icons.schedule_outlined,
                                                      v.durationLabel,
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Divider(
                                      height: 1,
                                      color: cs.outlineVariant
                                          .withValues(alpha: 0.4),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        if (v.streamType ==
                                            StreamType.direct) ...[
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () {
                                                Navigator.pop(ctx);
                                                _showStreamPreviewDialog(v);
                                              },
                                              icon: const Icon(
                                                Icons.play_arrow_rounded,
                                                size: 18,
                                              ),
                                              label: const Text('Preview'),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Expanded(
                                          child: FilledButton.icon(
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFFFF3B30),
                                              foregroundColor: Colors.white,
                                            ),
                                            onPressed: () {
                                              Navigator.pop(ctx);
                                              _showResolutionPickerDialog(v);
                                            },
                                            icon: const Icon(
                                              Icons.download_rounded,
                                              size: 18,
                                            ),
                                            label: Text(
                                              v.isAudio
                                                  ? 'Download Audio'
                                                  : 'Download',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
      ),
    );
  }


  Widget _buildDetectedPoster(DetectedVideo v, ColorScheme cs) {
    final fallback = Icon(
      v.isAudio ? Icons.audiotrack_rounded : Icons.movie_outlined,
      size: 30,
      color: cs.primary,
    );
    final raw = v.posterUrl?.trim() ?? '';
    if (raw.startsWith('data:image/')) {
      try {
        final commaIdx = raw.indexOf(',');
        if (commaIdx > 0) {
          final bytes = base64Decode(raw.substring(commaIdx + 1));
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => fallback,
          );
        }
      } catch (_) {}
      return fallback;
    }
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return Image.network(
        raw,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      );
    }
    return fallback;
  }
}
