import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../config/app_meta.dart';
import '../models/video_models.dart';
import '../services/auto_update_service.dart';
import '../services/browser_settings_service.dart';
import '../services/browser_storage_service.dart';
import '../services/vpn_service.dart';
import 'history_cache_screen.dart';
import 'vpn_screen.dart';

class SettingsScreen extends StatelessWidget {
  final BrowserSettingsService settings;
  final VpnService? vpnService;
  final AutoUpdateService? updater;
  final void Function(UpdateInfo)? onUpdateFound;
  final VoidCallback? onDataCleared;
  final VoidCallback? onOpenVideoEditor;

  const SettingsScreen({
    super.key,
    required this.settings,
    this.vpnService,
    this.updater,
    this.onUpdateFound,
    this.onDataCleared,
    this.onOpenVideoEditor,
  });

  Future<void> _clearAllBrowsingData(BuildContext context) async {
    final storage = BrowserStorageService();
    await storage.saveHistory([]);
    await CookieManager.instance().deleteAllCookies();
    await InAppWebViewController.clearAllCache();
    onDataCleared?.call();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cleared history, cookies, and web cache'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings & Shields'),
      ),
      body: AnimatedBuilder(
        animation: settings,
        builder: (context, _) {
          return ListView(
            children: [
              const _SectionHeader('Appearance (Day / Night)'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(
                      value: ThemeMode.light,
                      icon: Icon(Icons.light_mode),
                      label: Text('Day'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.dark,
                      icon: Icon(Icons.dark_mode),
                      label: Text('Night'),
                    ),
                    ButtonSegment(
                      value: ThemeMode.system,
                      icon: Icon(Icons.brightness_auto),
                      label: Text('Auto'),
                    ),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (selection) {
                    settings.setThemeMode(selection.first);
                  },
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Force Night Mode on Websites'),
                subtitle:
                    const Text('Applies dark filter to light-only websites'),
                value: settings.nightModeWebDefault,
                onChanged: settings.setNightModeWebDefault,
              ),
              const Divider(),
              const _SectionHeader('Background Play'),
              SwitchListTile(
                secondary: const Icon(
                  Icons.play_circle_outline,
                  color: Colors.deepOrange,
                ),
                title: const Text('Background Video & Audio Play'),
                subtitle: const Text(
                  'Keeps playing when switching tabs, minimizing, or locking screen',
                ),
                value: settings.backgroundPlayEnabled,
                onChanged: settings.setBackgroundPlayEnabled,
              ),
              const Divider(),
              const _SectionHeader('Magic VPN (Browser-Only / Full System)'),
              if (vpnService != null)
                AnimatedBuilder(
                  animation: vpnService!,
                  builder: (context, _) {
                    final vpn = vpnService!;
                    return Column(
                      children: [
                        SwitchListTile(
                          secondary: Icon(
                            Icons.vpn_lock,
                            color: vpn.isConnected ? Colors.green : Colors.blueGrey,
                          ),
                          title: Text(
                            vpn.isConnected
                                ? 'VPN Enabled (${vpn.activeScope.label})'
                                : 'VPN Disabled',
                          ),
                          subtitle: Text(vpn.statusMessage),
                          value: vpn.isConnected,
                          onChanged: vpn.isBusy
                              ? null
                              : (_) async {
                                  if (vpn.isConnected) {
                                    await vpn.disconnect();
                                  } else if (vpn.hasValidConfiguration) {
                                    await vpn.connect();
                                  } else {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => VpnScreen(
                                          settings: settings,
                                          vpnService: vpn,
                                        ),
                                      ),
                                    );
                                  }
                                },
                        ),
                        ListTile(
                          leading: const Icon(Icons.tune),
                          title: const Text('Configure VPN & Scope'),
                          subtitle: Text(
                            '${vpn.activeScope.label} • ${vpn.activeProtocol.label} • DNS ${settings.vpnDns}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => VpnScreen(
                                  settings: settings,
                                  vpnService: vpn,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              const Divider(),
              const _SectionHeader('Brave-Style Shields (Privacy)'),
              SwitchListTile(
                secondary: const Icon(Icons.shield, color: Colors.deepOrange),
                title: const Text('Block Ads & Trackers'),
                subtitle: const Text('Enabled by default across all tabs'),
                value: settings.adBlockEnabled,
                onChanged: settings.setAdBlockEnabled,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.open_in_new_off),
                title: const Text('Block Popups & Auto-Redirects'),
                subtitle: const Text('Stops unwanted ad popup windows'),
                value: settings.blockPopups,
                onChanged: settings.setBlockPopups,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.lock_outline),
                title: const Text('Upgrade Connections to HTTPS'),
                subtitle:
                    const Text('Automatically upgrades http:// to https://'),
                value: settings.httpsOnly,
                onChanged: settings.setHttpsOnly,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.visibility_off_outlined),
                title: const Text('Anti-Fingerprinting / Do Not Track'),
                subtitle: const Text('Signals websites not to track browsing'),
                value: settings.sendDoNotTrack,
                onChanged: settings.setSendDoNotTrack,
              ),
              const Divider(),
              const _SectionHeader('Browsing & Downloads'),
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('Default Search Engine'),
                subtitle: Text(settings.searchEngine.label),
                trailing: DropdownButton<SearchEngine>(
                  value: settings.searchEngine,
                  underline: const SizedBox.shrink(),
                  items: SearchEngine.values
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e.label),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) settings.setSearchEngine(v);
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.high_quality),
                title: const Text('Default Download Quality'),
                subtitle: Text(
                  settings.defaultDownloadResolution == 'original'
                      ? 'Original stream quality'
                      : settings.defaultDownloadResolution,
                ),
                trailing: DropdownButton<String>(
                  value: settings.defaultDownloadResolution,
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(
                      value: 'original',
                      child: Text('Original'),
                    ),
                    ...ResolutionPreset.all.map(
                      (p) => DropdownMenuItem(
                        value: p.id,
                        child: Text(p.id),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) settings.setDefaultDownloadResolution(v);
                  },
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.desktop_windows),
                title: const Text('Request Desktop Site by Default'),
                value: settings.desktopModeDefault,
                onChanged: settings.setDesktopModeDefault,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.code),
                title: const Text('Allow JavaScript'),
                subtitle: const Text('Required for most video players & sites'),
                value: settings.javascriptEnabled,
                onChanged: settings.setJavascriptEnabled,
              ),
              const Divider(),
              const _SectionHeader('Data & Storage'),
              ListTile(
                leading: const Icon(Icons.history_edu_outlined),
                title: const Text('Browse History & Cache Details'),
                subtitle: const Text(
                  'View visited sites, storage breakdown, and clear cache',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HistoryCacheScreen(
                        onDataCleared: onDataCleared,
                      ),
                    ),
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_sweep_outlined,
                  color: Colors.redAccent,
                ),
                title: const Text('Clear History, Cookies & Cache'),
                subtitle:
                    const Text('Does not delete your downloaded videos'),
                onTap: () => _clearAllBrowsingData(context),
              ),
              const Divider(),
              const _SectionHeader('Updates'),
              SwitchListTile(
                secondary: const Icon(Icons.system_update_alt),
                title: const Text('Auto-Check for Updates on Startup'),
                subtitle: const Text('Checks GitHub Releases for newer builds'),
                value: settings.autoCheckUpdates,
                onChanged: settings.setAutoCheckUpdates,
              ),
              ListTile(
                leading: const Icon(Icons.refresh),
                title: const Text('Check for Updates Now'),
                subtitle: const Text('Repo: ${AppMeta.githubRepo}'),
                onTap: () async {
                  final service = updater ?? AutoUpdateService();
                  final info = await service.checkForUpdate();
                  if (!context.mounted) return;
                  if (info != null) {
                    onUpdateFound?.call(info);
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('You are on the latest version (${AppMeta.fullVersion})'),
                      ),
                    );
                  }
                },
              ),
              const Divider(),
              const _SectionHeader('About'),
              const ListTile(
                leading: Icon(Icons.info_outline),
                title: Text(AppMeta.appName),
                subtitle: Text(
                  '${AppMeta.fullVersion} • ${AppMeta.packageName}\nNon-DRM video streams only',
                ),
                isThreeLine: true,
              ),
              if (onOpenVideoEditor != null) ...[
                const _SectionHeader('Media Tools'),
                ListTile(
                  leading: const Icon(Icons.content_cut_rounded),
                  title: const Text('Video Clip Editor'),
                  subtitle: const Text('Open, trim, cut & render any downloaded or local video (120p–4K)'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onOpenVideoEditor,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.6,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
