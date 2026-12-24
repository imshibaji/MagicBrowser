part of '../browser_screen.dart';

extension _BrowserDownloadsPreviewExt on _BrowserScreenState {
  void _showResolutionPickerDialog(DetectedVideo video) {
    final nameController = TextEditingController(text: video.title);
    final defRes = widget.settings.defaultDownloadResolution;
    ResolutionPreset? selectedPreset = (video.isAudio || defRes == 'original')
        ? null
        : ResolutionPreset.all.firstWhere(
            (p) => p.id == defRes,
            orElse: () => ResolutionPreset.all[4],
          );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final estSelected = selectedPreset == null
                ? video.sourceSizeLabel
                : selectedPreset!.estimateSizeLabel(video.durationSeconds);

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 14,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              video.isAudio ? 'Save Audio File' : 'Choose Video Name & Resolution',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: 0.6),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Format: ${video.typeBadge} • Resolution: ${video.resolutionLabel}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Duration: ${video.durationLabel} • Source Size: ${video.sourceSizeLabel}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: nameController,
                              decoration: const InputDecoration(
                                labelText: 'File Name',
                                border: OutlineInputBorder(),
                                isDense: true,
                                prefixIcon: Icon(Icons.edit_outlined),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Select Quality & Estimated Size',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ChoiceChip(
                                  label: Text(
                                    video.height != null
                                        ? 'Original (${video.height}p • ${video.sourceSizeLabel})'
                                        : 'Original (${video.sourceSizeLabel})',
                                  ),
                                  selected: selectedPreset == null,
                                  onSelected: (_) =>
                                      setModalState(() => selectedPreset = null),
                                ),
                                ...ResolutionPreset.all.map(
                                  (preset) => ChoiceChip(
                                    label: Text(
                                      '${preset.id} (${preset.estimateSizeLabel(video.durationSeconds)})',
                                    ),
                                    selected: selectedPreset?.id == preset.id,
                                    onSelected: (_) => setModalState(
                                      () => selectedPreset = preset,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () async {
                          final chosenName = nameController.text.trim();
                          await widget.downloadManager.enqueueDownload(
                            video,
                            customName: chosenName.isEmpty
                                ? video.title
                                : chosenName,
                            targetResolution: selectedPreset,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              behavior: SnackBarBehavior.floating,
                              margin: const EdgeInsets.fromLTRB(12, 0, 12, 60),
                              content: const Text(
                                'Download started in background',
                              ),
                              duration: const Duration(seconds: 2),
                              action: SnackBarAction(
                                label: 'View',
                                onPressed: widget.onOpenDownloadsTab,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.download),
                        label: Text(
                          selectedPreset == null
                              ? 'Download Original ($estSelected)'
                              : 'Download as ${selectedPreset!.id} MP4 ($estSelected)',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showStreamPreviewDialog(DetectedVideo video) {
    final safeUrl = video.url.replaceAll('"', '&quot;');
    final mediaTag = video.isAudio
        ? '<audio id="vb_prev" controls autoplay muted style="width:100%;" src="$safeUrl"></audio>'
        : '<video id="vb_prev" controls autoplay muted playsinline style="width:100%;max-height:55vh;background:#000;" src="$safeUrl"></video>';
    final html = '''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>
  html, body { margin: 0; padding: 12px; background: #0d1117; color: #e6edf3; font-family: sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100%; box-sizing: border-box; }
</style>
</head>
<body>$mediaTag</body>
</html>
''';
    bool isMuted = true;
    InAppWebViewController? previewController;
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text(
            video.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          content: SizedBox(
            width: 420,
            height: video.isAudio ? 110 : 260,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: InAppWebView(
                initialData: InAppWebViewInitialData(
                  data: html,
                  baseUrl: WebUri(
                    video.pageUrl.isNotEmpty ? video.pageUrl : video.url,
                  ),
                ),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  mediaPlaybackRequiresUserGesture: false,
                  allowsInlineMediaPlayback: true,
                ),
                onWebViewCreated: (c) => previewController = c,
              ),
            ),
          ),
          actions: [
            IconButton(
              tooltip: isMuted ? 'Unmute preview' : 'Mute preview',
              icon: Icon(
                isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
              ),
              onPressed: () async {
                final next = !isMuted;
                setDialogState(() => isMuted = next);
                await previewController?.evaluateJavascript(
                  source:
                      "var m=document.getElementById('vb_prev');if(m){m.muted=$next;}",
                );
              },
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Close'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogCtx);
                _showResolutionPickerDialog(video);
              },
              icon: const Icon(Icons.download, size: 18),
              label: Text(video.isAudio ? 'Download Audio' : 'Download'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _streamMetaChip(BuildContext context, IconData icon, String label) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: cs.onSurfaceVariant),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _normalizeGroupTitle(String rawTitle) {
    var t = rawTitle.trim().toLowerCase();
    t = t.replaceAll(
      RegExp(r'[\s_-]*(part|clip|ep|episode|seg|segment|ch|chapter)?[\s_#\-]*\d+\s*$'),
      '',
    );
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.isEmpty ? rawTitle.trim().toLowerCase() : t;
  }

}
