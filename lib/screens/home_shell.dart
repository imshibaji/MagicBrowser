import 'package:flutter/material.dart';

import '../config/app_meta.dart';
import '../services/auto_update_service.dart';
import '../services/browser_settings_service.dart';
import '../services/download_manager.dart';
import '../services/vpn_service.dart';
import 'browser_screen.dart';
import 'converter_screen.dart';
import 'downloads_screen.dart';
import 'settings_screen.dart';
import 'video_clip_editor_screen.dart';
import 'vpn_screen.dart';

/// Real full-screen browser shell without any NavigationRail or Bottom NavigationBar.
/// Downloads, Video Converter, and Settings open cleanly on top like a real desktop/mobile browser.
class HomeShell extends StatefulWidget {
  final BrowserSettingsService settings;
  final VpnService vpnService;

  const HomeShell({
    super.key,
    required this.settings,
    required this.vpnService,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final DownloadManager _downloadManager = DownloadManager();
  final AutoUpdateService _updater = AutoUpdateService();

  @override
  void initState() {
    super.initState();
    if (widget.settings.autoCheckUpdates) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _checkUpdatesQuietly());
    }
  }

  Future<void> _checkUpdatesQuietly() async {
    final update = await _updater.checkForUpdate();
    if (update == null || !mounted) return;
    _showUpdateDialog(update);
  }

  String _formatReleaseNotes(String raw) {
    final out = <String>[];
    for (final rawLine in raw.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;
      if (RegExp(r'^\|?[\s:\-]+(\|[\s:\-]+)+\|?$').hasMatch(line)) continue;
      if (line.startsWith('#')) {
        line = line.replaceFirst(RegExp(r'^#+\s*'), '');
      }
      if (line.startsWith('|') && line.endsWith('|')) {
        final cells = line
            .split('|')
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toList();
        if (cells.length == 2 &&
            cells[0].toLowerCase() == 'platform' &&
            cells[1].toLowerCase() == 'status') {
          continue;
        }
        if (cells.isNotEmpty) line = cells.join(': ');
      }
      line = line.replaceAll('**', '').replaceAll('`', '');
      out.add(line);
    }
    return out.isEmpty ? 'Bug fixes and improvements.' : out.join('\n');
  }

  Future<void> _showUpdateDialog(UpdateInfo info) async {
    String? downloadedPath = await _updater.findExistingDownload(info);
    if (!mounted) return;

    double progress = downloadedPath != null ? 1.0 : 0;
    bool downloading = false;
    bool installing = false;
    String statusText = downloadedPath != null
        ? 'Downloaded locally and ready to install.'
        : '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final hasLocalFile = downloadedPath != null;
          return AlertDialog(
            title: Text('Update Available: ${info.tagName}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Current: ${AppMeta.fullVersion} • Source: ${AppMeta.githubRepo}',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _formatReleaseNotes(info.releaseNotes),
                    maxLines: 6,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (downloading) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                    ),
                  ],
                  if (hasLocalFile) ...[
                    const SizedBox(height: 10),
                    Text(
                      'Saved at:\n$downloadedPath',
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                  if (statusText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      statusText,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: statusText.toLowerCase().contains('failed') ||
                                statusText.toLowerCase().contains('dropped') ||
                                statusText.toLowerCase().contains('error') ||
                                statusText.toLowerCase().contains('enable ')
                            ? Colors.orange
                            : Colors.green,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: (downloading || installing)
                    ? null
                    : () => Navigator.pop(ctx),
                child: const Text('Later'),
              ),
              if (hasLocalFile)
                TextButton.icon(
                  onPressed: (downloading || installing)
                      ? null
                      : () async {
                          final msg =
                              await _updater.revealUpdateFile(downloadedPath!);
                          if (!ctx.mounted) return;
                          setDialogState(() => statusText = msg);
                        },
                  icon: const Icon(Icons.folder_open, size: 17),
                  label: const Text('Open Folder'),
                ),
              if (!hasLocalFile && info.assetDownloadUrl != null)
                FilledButton.icon(
                  onPressed: downloading
                      ? null
                      : () async {
                          setDialogState(() {
                            downloading = true;
                            statusText =
                                'Downloading ${info.assetName ?? ''}...';
                          });
                          try {
                            final path = await _updater.downloadUpdateAsset(
                              info,
                              onProgress: (p, msg) => setDialogState(() {
                                progress = p;
                                statusText = msg;
                              }),
                            );
                            if (!ctx.mounted) return;
                            if (path == null) {
                              setDialogState(() {
                                downloading = false;
                                statusText =
                                    'Download failed. Please retry or open GitHub Releases.';
                              });
                              return;
                            }
                            setDialogState(() {
                              downloading = false;
                              downloadedPath = path;
                              statusText =
                                  'Downloaded locally! Tap Install Update to upgrade.';
                            });
                          } catch (e) {
                            if (!ctx.mounted) return;
                            setDialogState(() {
                              downloading = false;
                              statusText =
                                  AutoUpdateService.formatFriendlyError(e);
                            });
                          }
                        },
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text('Download Update'),
                ),
              if (hasLocalFile)
                FilledButton.icon(
                  onPressed: installing
                      ? null
                      : () async {
                          setDialogState(() {
                            installing = true;
                            statusText = 'Launching installer...';
                          });
                          final msg = await _updater
                              .installAndRestart(downloadedPath!);
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            installing = false;
                            statusText = msg;
                          });
                        },
                  icon: const Icon(Icons.system_update, size: 18),
                  label: const Text('Install Update'),
                ),
            ],
          );
        },
      ),
    );
  }

  void _openDownloadsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DownloadsScreen(
          downloadManager: _downloadManager,
          onConvertRequested: _openConverterPage,
        ),
      ),
    );
  }

  void _openConverterPage([String? preselectedPath]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ConverterScreen(
          downloadManager: _downloadManager,
          preselectedPath: preselectedPath,
        ),
      ),
    );
  }

  void _openVpnPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VpnScreen(
          settings: widget.settings,
          vpnService: widget.vpnService,
        ),
      ),
    );
  }

  void _openVideoEditorPage() {
    final videos = _downloadManager.completedTasks.where((t) => !t.isAudio).toList();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VideoClipEditorScreen(
          task: videos.isNotEmpty ? videos.first : null,
          downloadManager: _downloadManager,
          onConvertRequested: _openConverterPage,
        ),
      ),
    );
  }

  void _openSettingsPage() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          settings: widget.settings,
          vpnService: widget.vpnService,
          updater: _updater,
          onUpdateFound: _showUpdateDialog,
          onOpenVideoEditor: _openVideoEditorPage,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BrowserScreen(
      downloadManager: _downloadManager,
      settings: widget.settings,
      vpnService: widget.vpnService,
      onOpenDownloadsTab: _openDownloadsPage,
      onOpenConverterTab: _openConverterPage,
      onOpenSettingsTab: _openSettingsPage,
      onOpenVpnTab: _openVpnPage,
    );
  }
}
