import 'package:flutter/material.dart';

import '../config/app_meta.dart';
import '../services/auto_update_service.dart';
import '../services/browser_settings_service.dart';
import '../services/download_manager.dart';
import 'browser_screen.dart';
import 'converter_screen.dart';
import 'downloads_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  final BrowserSettingsService settings;

  const HomeShell({super.key, required this.settings});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final DownloadManager _downloadManager = DownloadManager();
  final AutoUpdateService _updater = AutoUpdateService();
  int _currentIndex = 0;
  String? _converterPreselectedPath;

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

  void _showUpdateDialog(UpdateInfo info) {
    double progress = 0;
    bool downloading = false;
    String statusText = '';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text('Update Available: ${info.tagName}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Current: ${AppMeta.fullVersion} • Source: ${AppMeta.githubRepo}'),
                const SizedBox(height: 8),
                Text(
                  info.releaseNotes,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
                if (downloading) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: progress > 0 ? progress : null),
                  const SizedBox(height: 4),
                  Text('Downloading ${(progress * 100).toStringAsFixed(0)}%...'),
                ],
                if (statusText.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    statusText,
                    style: const TextStyle(fontSize: 12, color: Colors.green),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: downloading ? null : () => Navigator.pop(ctx),
                child: const Text('Later'),
              ),
              if (info.assetDownloadUrl != null)
                FilledButton.icon(
                  onPressed: downloading
                      ? null
                      : () async {
                          setDialogState(() {
                            downloading = true;
                            statusText = 'Downloading ${info.assetName ?? ''}...';
                          });
                          final path = await _updater.downloadUpdateAsset(
                            info,
                            onProgress: (p) =>
                                setDialogState(() => progress = p),
                          );
                          if (path == null) {
                            setDialogState(() {
                              downloading = false;
                              statusText = 'Download failed. Please retry.';
                            });
                            return;
                          }
                          setDialogState(() {
                            downloading = false;
                            statusText = 'Installing & restarting...';
                          });
                          final msg = await _updater.installAndRestart(path);
                          if (!ctx.mounted) return;
                          setDialogState(() => statusText = msg);
                        },
                  icon: const Icon(Icons.system_update, size: 18),
                  label: const Text('Update & Restart'),
                ),
            ],
          );
        },
      ),
    );
  }

  void _openDownloadsTab() {
    setState(() => _currentIndex = 1);
  }

  void _openSettingsTab() {
    setState(() => _currentIndex = 3);
  }

  void _openConverterForFile(String path) {
    setState(() {
      _converterPreselectedPath = path;
      _currentIndex = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      BrowserScreen(
        downloadManager: _downloadManager,
        settings: widget.settings,
        onOpenDownloadsTab: _openDownloadsTab,
        onOpenSettingsTab: _openSettingsTab,
      ),
      DownloadsScreen(
        downloadManager: _downloadManager,
        onConvertRequested: _openConverterForFile,
      ),
      ConverterScreen(
        downloadManager: _downloadManager,
        preselectedPath: _converterPreselectedPath,
      ),
      SettingsScreen(
        settings: widget.settings,
        updater: _updater,
        onUpdateFound: _showUpdateDialog,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 800;
        final isExtended = constraints.maxWidth >= 1150;

        if (isWide) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _currentIndex,
                  extended: isExtended,
                  minExtendedWidth: 196,
                  onDestinationSelected: (idx) =>
                      setState(() => _currentIndex = idx),
                  leading: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: isExtended
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.asset(
                                  'assets/icon/magic_browser_icon.png',
                                  width: 28,
                                  height: 28,
                                  errorBuilder: (_, __, ___) => const Icon(
                                    Icons.shield,
                                    color: Colors.deepOrange,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                AppMeta.appName,
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ],
                          )
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.asset(
                              'assets/icon/magic_browser_icon.png',
                              width: 30,
                              height: 30,
                              errorBuilder: (_, __, ___) => const Icon(
                                Icons.shield,
                                color: Colors.deepOrange,
                              ),
                            ),
                          ),
                  ),
                  trailing: Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: IconButton(
                          tooltip: 'Toggle Day / Night',
                          icon: Icon(
                            Theme.of(context).brightness == Brightness.dark
                                ? Icons.light_mode
                                : Icons.dark_mode,
                          ),
                          onPressed: widget.settings.toggleDayNight,
                        ),
                      ),
                    ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.public),
                      label: Text('Browser'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.download),
                      label: Text('Downloads'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.high_quality),
                      label: Text('Converter'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.settings),
                      label: Text('Settings'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(
                  child: IndexedStack(
                    index: _currentIndex,
                    children: pages,
                  ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          body: IndexedStack(
            index: _currentIndex,
            children: pages,
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _currentIndex,
            onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.public),
                label: 'Browser',
              ),
              NavigationDestination(
                icon: Icon(Icons.download),
                label: 'Downloads',
              ),
              NavigationDestination(
                icon: Icon(Icons.high_quality),
                label: 'Converter',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings),
                label: 'Settings',
              ),
            ],
          ),
        );
      },
    );
  }
}
