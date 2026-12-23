import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_meta.dart';

enum SearchEngine {
  brave('Brave Search', 'https://search.brave.com/search?q='),
  duckduckgo('DuckDuckGo', 'https://duckduckgo.com/?q='),
  google('Google', 'https://www.google.com/search?q='),
  bing('Bing', 'https://www.bing.com/search?q=');

  final String label;
  final String queryPrefix;
  const SearchEngine(this.label, this.queryPrefix);

  static SearchEngine fromName(String? name) {
    return SearchEngine.values.firstWhere(
      (e) => e.name == name,
      orElse: () => SearchEngine.brave,
    );
  }
}

class BrowserSettingsService extends ChangeNotifier {
  // Appearance (Day / Night / System)
  ThemeMode themeMode = ThemeMode.system;

  // Brave-style Shields
  bool adBlockEnabled = true;
  bool blockPopups = true;
  bool httpsOnly = true;
  bool sendDoNotTrack = true;

  // Mobile Media & Playback Features
  bool backgroundPlayEnabled = true;
  bool autoPipOnMinimize = true;

  // General (defaults to Desktop mode on Windows/macOS/Linux)
  bool javascriptEnabled = true;
  bool desktopModeDefault = AppMeta.isDesktopPlatform;
  bool nightModeWebDefault = false;
  bool autoCheckUpdates = true;
  SearchEngine searchEngine = SearchEngine.brave;
  String defaultDownloadResolution = 'original'; // 'original' or '144p'..'2160p'

  // Magic VPN (Browser-Only & Full-System)
  bool vpnEnabled = false;
  String vpnScope = 'browserOnly'; // 'browserOnly' | 'systemWide'
  String vpnProtocol = 'socks5'; // 'socks5' | 'http' | 'wireguard'
  String vpnServerName = '';
  String vpnProxyHost = '';
  String vpnProxyPort = '1080';
  String vpnDns = '1.1.1.1';
  String vpnWireGuardConfig = '';
  bool vpnKillSwitch = false;
  bool vpnAutoConnect = false;

  Future<File> _settingsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/magic_browser_settings.json');
  }

  Future<void> load() async {
    try {
      final f = await _settingsFile();
      if (!await f.exists()) return;
      final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final tm = map['themeMode']?.toString();
      themeMode = tm == 'light'
          ? ThemeMode.light
          : (tm == 'dark' ? ThemeMode.dark : ThemeMode.system);
      adBlockEnabled = map['adBlockEnabled'] as bool? ?? true;
      blockPopups = map['blockPopups'] as bool? ?? true;
      httpsOnly = map['httpsOnly'] as bool? ?? true;
      sendDoNotTrack = map['sendDoNotTrack'] as bool? ?? true;
      backgroundPlayEnabled = map['backgroundPlayEnabled'] as bool? ?? true;
      autoPipOnMinimize = map['autoPipOnMinimize'] as bool? ?? true;
      javascriptEnabled = map['javascriptEnabled'] as bool? ?? true;
      desktopModeDefault =
          map['desktopModeDefault'] as bool? ?? AppMeta.isDesktopPlatform;
      nightModeWebDefault = map['nightModeWebDefault'] as bool? ?? false;
      autoCheckUpdates = map['autoCheckUpdates'] as bool? ?? true;
      searchEngine = SearchEngine.fromName(map['searchEngine']?.toString());
      defaultDownloadResolution =
          map['defaultDownloadResolution']?.toString() ?? 'original';
      vpnEnabled = map['vpnEnabled'] as bool? ?? false;
      vpnScope = map['vpnScope']?.toString() ?? 'browserOnly';
      vpnProtocol = map['vpnProtocol']?.toString() ?? 'socks5';
      vpnServerName = map['vpnServerName']?.toString() ?? '';
      vpnProxyHost = map['vpnProxyHost']?.toString() ?? '';
      vpnProxyPort = map['vpnProxyPort']?.toString() ?? '1080';
      vpnDns = map['vpnDns']?.toString() ?? '1.1.1.1';
      vpnWireGuardConfig = map['vpnWireGuardConfig']?.toString() ?? '';
      vpnKillSwitch = map['vpnKillSwitch'] as bool? ?? false;
      vpnAutoConnect = map['vpnAutoConnect'] as bool? ?? false;
      notifyListeners();
    } catch (_) {
      // Safe Brave-style defaults
    }
  }

  Future<void> _save() async {
    final f = await _settingsFile();
    await f.writeAsString(
      jsonEncode({
        'themeMode': themeMode.name,
        'adBlockEnabled': adBlockEnabled,
        'blockPopups': blockPopups,
        'httpsOnly': httpsOnly,
        'sendDoNotTrack': sendDoNotTrack,
        'backgroundPlayEnabled': backgroundPlayEnabled,
        'autoPipOnMinimize': autoPipOnMinimize,
        'javascriptEnabled': javascriptEnabled,
        'desktopModeDefault': desktopModeDefault,
        'nightModeWebDefault': nightModeWebDefault,
        'autoCheckUpdates': autoCheckUpdates,
        'searchEngine': searchEngine.name,
        'defaultDownloadResolution': defaultDownloadResolution,
        'vpnEnabled': vpnEnabled,
        'vpnScope': vpnScope,
        'vpnProtocol': vpnProtocol,
        'vpnServerName': vpnServerName,
        'vpnProxyHost': vpnProxyHost,
        'vpnProxyPort': vpnProxyPort,
        'vpnDns': vpnDns,
        'vpnWireGuardConfig': vpnWireGuardConfig,
        'vpnKillSwitch': vpnKillSwitch,
        'vpnAutoConnect': vpnAutoConnect,
      }),
    );
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await _save();
  }

  Future<void> toggleDayNight() async {
    themeMode = themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await _save();
  }

  Future<void> setAdBlockEnabled(bool v) async {
    adBlockEnabled = v;
    await _save();
  }

  Future<void> setBlockPopups(bool v) async {
    blockPopups = v;
    await _save();
  }

  Future<void> setHttpsOnly(bool v) async {
    httpsOnly = v;
    await _save();
  }

  Future<void> setSendDoNotTrack(bool v) async {
    sendDoNotTrack = v;
    await _save();
  }

  Future<void> setBackgroundPlayEnabled(bool v) async {
    backgroundPlayEnabled = v;
    await _save();
  }

  Future<void> setAutoPipOnMinimize(bool v) async {
    autoPipOnMinimize = v;
    await _save();
  }

  Future<void> setJavascriptEnabled(bool v) async {
    javascriptEnabled = v;
    await _save();
  }

  Future<void> setDesktopModeDefault(bool v) async {
    desktopModeDefault = v;
    await _save();
  }

  Future<void> setNightModeWebDefault(bool v) async {
    nightModeWebDefault = v;
    await _save();
  }

  Future<void> setAutoCheckUpdates(bool v) async {
    autoCheckUpdates = v;
    await _save();
  }

  Future<void> setSearchEngine(SearchEngine engine) async {
    searchEngine = engine;
    await _save();
  }

  Future<void> setDefaultDownloadResolution(String id) async {
    defaultDownloadResolution = id;
    await _save();
  }

  Future<void> setVpnEnabled(bool v) async {
    vpnEnabled = v;
    await _save();
  }

  Future<void> setVpnScope(String scope) async {
    vpnScope = scope;
    await _save();
  }

  Future<void> setVpnProtocol(String protocol) async {
    vpnProtocol = protocol;
    await _save();
  }

  Future<void> setVpnKillSwitch(bool v) async {
    vpnKillSwitch = v;
    await _save();
  }

  Future<void> setVpnAutoConnect(bool v) async {
    vpnAutoConnect = v;
    await _save();
  }

  Future<void> saveVpnConfig({
    required String serverName,
    required String proxyHost,
    required String proxyPort,
    required String dns,
    required String wireGuardConfig,
  }) async {
    vpnServerName = serverName;
    vpnProxyHost = proxyHost;
    vpnProxyPort = proxyPort;
    vpnDns = dns;
    vpnWireGuardConfig = wireGuardConfig;
    await _save();
  }
}
