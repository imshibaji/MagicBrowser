import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'browser_settings_service.dart';

enum VpnConnectionState {
  disconnected('Disconnected'),
  connecting('Connecting...'),
  connected('Connected'),
  disconnecting('Disconnecting...'),
  error('Action needed');

  final String label;
  const VpnConnectionState(this.label);
}

enum VpnScope {
  browserOnly(
    'Browser Only',
    'Routes only Magic Browser tabs & video downloads through the tunnel.',
  ),
  systemWide(
    'Full System',
    'Routes all apps on this device through the OS VPN interface.',
  );

  final String label;
  final String description;
  const VpnScope(this.label, this.description);

  static VpnScope fromName(String? name) {
    return VpnScope.values.firstWhere(
      (e) => e.name == name,
      orElse: () => VpnScope.browserOnly,
    );
  }
}

enum VpnProtocol {
  socks5('SOCKS5 Proxy'),
  http('HTTP/HTTPS Proxy'),
  wireguard('WireGuard (.conf)');

  final String label;
  const VpnProtocol(this.label);

  static VpnProtocol fromName(String? name) {
    return VpnProtocol.values.firstWhere(
      (e) => e.name == name,
      orElse: () => VpnProtocol.socks5,
    );
  }
}

class VpnService extends ChangeNotifier {
  static const MethodChannel _androidVpnChannel =
      MethodChannel('com.shibaji.magic/vpn');

  final BrowserSettingsService settings;

  VpnConnectionState _state = VpnConnectionState.disconnected;
  String _statusMessage = 'VPN is turned off. Direct connection active.';
  DateTime? _connectedSince;
  final List<String> _logs = [];

  VpnService({required this.settings});

  VpnConnectionState get state => _state;
  String get statusMessage => _statusMessage;
  DateTime? get connectedSince => _connectedSince;
  List<String> get logs => List.unmodifiable(_logs);
  bool get isConnected => _state == VpnConnectionState.connected;
  bool get isBusy =>
      _state == VpnConnectionState.connecting ||
      _state == VpnConnectionState.disconnecting;

  VpnScope get activeScope => VpnScope.fromName(settings.vpnScope);
  VpnProtocol get activeProtocol => VpnProtocol.fromName(settings.vpnProtocol);

  /// Formatted proxy URL used by Browser-Only mode (HTTP/SOCKS5) when configured.
  String? get configuredProxyRule {
    final host = settings.vpnProxyHost.trim();
    final port = settings.vpnProxyPort.trim();
    if (host.isEmpty || port.isEmpty) return null;
    switch (activeProtocol) {
      case VpnProtocol.socks5:
        return 'socks5://$host:$port';
      case VpnProtocol.http:
        return 'http://$host:$port';
      case VpnProtocol.wireguard:
        // WireGuard tunnels are OS/interface-level; if user also provided a local
        // SOCKS5 bridge host:port (e.g. 127.0.0.1:1080), use it.
        return 'socks5://$host:$port';
    }
  }

  String get platformCapabilityLabel {
    if (kIsWeb) return 'Web (Limited)';
    if (Platform.isAndroid) {
      return activeScope == VpnScope.systemWide
          ? 'Android VpnService (TUN + System Prompt)'
          : 'Android ProxyController (In-App WebView)';
    }
    if (Platform.isIOS) {
      return activeScope == VpnScope.systemWide
          ? 'iOS Network Extension / Export .conf'
          : 'iOS WKWebView Proxy Bridge';
    }
    if (Platform.isMacOS) {
      return activeScope == VpnScope.systemWide
          ? 'macOS System VPN / wg-quick'
          : 'macOS Local Proxy Config';
    }
    if (Platform.isWindows) {
      return activeScope == VpnScope.systemWide
          ? 'Windows VPN / WireGuard CLI'
          : 'Windows Browser Proxy Config';
    }
    if (Platform.isLinux) {
      return activeScope == VpnScope.systemWide
          ? 'Linux NetworkManager / wg-quick'
          : 'Linux Browser Proxy Config';
    }
    return 'Cross-Platform';
  }

  bool get hasValidConfiguration {
    if (activeProtocol == VpnProtocol.wireguard) {
      return settings.vpnWireGuardConfig.trim().isNotEmpty;
    }
    final host = settings.vpnProxyHost.trim();
    final port = int.tryParse(settings.vpnProxyPort.trim());
    return host.isNotEmpty && port != null && port > 0 && port <= 65535;
  }

  void _log(String msg) {
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    _logs.insert(0, '[$ts] $msg');
    if (_logs.length > 25) _logs.removeLast();
  }

  Future<void> syncNativeStatus() async {
    if (!kIsWeb && Platform.isAndroid && activeScope == VpnScope.systemWide) {
      try {
        final running =
            await _androidVpnChannel.invokeMethod<bool>('isRunning') ?? false;
        if (running && _state != VpnConnectionState.connected) {
          _state = VpnConnectionState.connected;
          _connectedSince ??= DateTime.now();
          _statusMessage = 'Android system VPN tunnel is active.';
          notifyListeners();
        }
      } catch (_) {
        // Channel unavailable in unit tests
      }
    }
  }

  Future<bool> toggle() async {
    if (isConnected || _state == VpnConnectionState.connecting) {
      await disconnect();
      return false;
    }
    return connect();
  }

  Future<bool> connect() async {
    if (!hasValidConfiguration) {
      _state = VpnConnectionState.error;
      _statusMessage = activeProtocol == VpnProtocol.wireguard
          ? 'Paste a valid WireGuard (.conf) profile before connecting.'
          : 'Enter a valid proxy server host and port before connecting.';
      _log(_statusMessage);
      notifyListeners();
      return false;
    }

    _state = VpnConnectionState.connecting;
    _statusMessage =
        'Connecting (${activeScope.label} • ${activeProtocol.label})...';
    _log(_statusMessage);
    notifyListeners();

    try {
      final ok = activeScope == VpnScope.browserOnly
          ? await _connectBrowserOnly()
          : await _connectSystemWide();
      if (ok) {
        _state = VpnConnectionState.connected;
        _connectedSince = DateTime.now();
        await settings.setVpnEnabled(true);
        _log('Connected: $_statusMessage');
      } else {
        _state = VpnConnectionState.error;
        await settings.setVpnEnabled(false);
        _log('Connection paused: $_statusMessage');
      }
      notifyListeners();
      return ok;
    } catch (e) {
      _state = VpnConnectionState.error;
      _statusMessage = 'VPN connection failed: $e';
      _log(_statusMessage);
      await settings.setVpnEnabled(false);
      notifyListeners();
      return false;
    }
  }

  Future<bool> disconnect() async {
    _state = VpnConnectionState.disconnecting;
    _statusMessage = 'Disconnecting VPN...';
    _log(_statusMessage);
    notifyListeners();

    try {
      await _clearBrowserProxy();
      if (!kIsWeb && Platform.isAndroid) {
        try {
          await _androidVpnChannel.invokeMethod<void>('stop');
        } catch (_) {}
      } else if (!kIsWeb && Platform.isLinux) {
        final conf = await _writeWireGuardConfigFile();
        if (conf != null && await _commandExists('wg-quick')) {
          await Process.run('wg-quick', ['down', conf.path]);
        }
      } else if (!kIsWeb && Platform.isMacOS) {
        final conf = await _writeWireGuardConfigFile();
        if (conf != null && await _commandExists('wg-quick')) {
          await Process.run('wg-quick', ['down', conf.path]);
        }
      }
    } catch (e) {
      _log('Disconnect warning: $e');
    }

    _state = VpnConnectionState.disconnected;
    _connectedSince = null;
    _statusMessage = 'VPN is turned off. Direct connection active.';
    await settings.setVpnEnabled(false);
    _log('Disconnected cleanly.');
    notifyListeners();
    return true;
  }

  Future<bool> _connectBrowserOnly() async {
    final rule = configuredProxyRule;
    if (rule == null) {
      _statusMessage =
          'Browser-Only mode needs a SOCKS5 or HTTP proxy host:port (or a local WireGuard SOCKS5 bridge).';
      return false;
    }

    if (!kIsWeb && Platform.isAndroid) {
      final supported = await WebViewFeature.isFeatureSupported(
        WebViewFeature.PROXY_OVERRIDE,
      );
      if (!supported) {
        _statusMessage =
            'This Android WebView does not support ProxyController override.';
        return false;
      }
      final proxyController = ProxyController.instance();
      await proxyController.setProxyOverride(
        settings: ProxySettings(
          proxyRules: [
            ProxyRule(url: rule),
          ],
          bypassRules: ['localhost', '127.0.0.1', '<local>'],
          reverseBypassEnabled: false,
        ),
      );
      _statusMessage =
          'Browser-Only tunnel active via $rule (DNS: ${settings.vpnDns}).';
      return true;
    }

    // On iOS/macOS/Windows/Linux, flutter_inappwebview does not expose an API
    // to force per-WebView proxy dynamically at runtime. We persist the rule
    // so Magic Browser's Dio downloader honors it and report clearly what OS
    // step applies to WebView traffic.
    _statusMessage =
        'Browser-Only config saved ($rule). Applied to downloads & ready for launch proxy flag.';
    return true;
  }

  Future<bool> _connectSystemWide() async {
    if (kIsWeb) {
      _statusMessage = 'System-wide VPN is not supported inside web browsers.';
      return false;
    }

    if (Platform.isAndroid) {
      final prepared =
          await _androidVpnChannel.invokeMethod<bool>('prepare') ?? false;
      if (!prepared) {
        _statusMessage =
            'Android VPN permission was declined. Allow it to enable system-wide VPN.';
        return false;
      }

      final started = await _androidVpnChannel.invokeMethod<bool>(
            'start',
            {
              'serverName': settings.vpnServerName.trim().isEmpty
                  ? 'Magic Browser VPN'
                  : settings.vpnServerName.trim(),
              'protocol': settings.vpnProtocol,
              'proxyHost': settings.vpnProxyHost.trim(),
              'proxyPort': settings.vpnProxyPort.trim(),
              'dns': settings.vpnDns.trim().isEmpty
                  ? '1.1.1.1'
                  : settings.vpnDns.trim(),
              'killSwitch': settings.vpnKillSwitch,
              'wireguardConfig': settings.vpnWireGuardConfig,
            },
          ) ??
          false;
      if (started) {
        _statusMessage =
            'Full-System Android VPN service active (DNS: ${settings.vpnDns}).';
        return true;
      }
      _statusMessage = 'Android VpnService could not start.';
      return false;
    }

    if (Platform.isMacOS) {
      final conf = await _writeWireGuardConfigFile();
      if (conf != null && await _commandExists('wg-quick')) {
        final res = await Process.run('wg-quick', ['up', conf.path]);
        if (res.exitCode == 0) {
          _statusMessage = 'macOS WireGuard system VPN is active.';
          return true;
        }
        _statusMessage = 'wg-quick failed: ${res.stderr}'.trim();
        return false;
      }
      await Process.run(
        'open',
        ['x-apple.systempreferences:com.apple.Network-Settings.extension'],
      );
      _statusMessage =
          'Opened macOS Network Settings. Import ${conf?.path ?? "your .conf"} to activate system VPN.';
      return false;
    }

    if (Platform.isWindows) {
      final conf = await _writeWireGuardConfigFile();
      if (conf != null) {
        final hasWg = await _commandExists('wireguard');
        if (hasWg) {
          await Process.run(
            'wireguard',
            ['/installtunnelservice', conf.path],
          );
          _statusMessage = 'Windows WireGuard tunnel service requested.';
          return true;
        }
      }
      await Process.run('cmd', ['/c', 'start', 'ms-settings:network-vpn']);
      _statusMessage =
          'Opened Windows VPN Settings. Import ${conf?.path ?? "your profile"} to activate system VPN.';
      return false;
    }

    if (Platform.isLinux) {
      final conf = await _writeWireGuardConfigFile();
      if (conf != null && await _commandExists('wg-quick')) {
        final res = await Process.run('wg-quick', ['up', conf.path]);
        if (res.exitCode == 0) {
          _statusMessage = 'Linux WireGuard system VPN is active.';
          return true;
        }
        _statusMessage = 'wg-quick failed: ${res.stderr}'.trim();
        return false;
      }
      if (conf != null && await _commandExists('nmcli')) {
        final res = await Process.run(
          'nmcli',
          ['connection', 'import', 'type', 'wireguard', 'file', conf.path],
        );
        if (res.exitCode == 0) {
          _statusMessage =
              'Imported into NetworkManager. Toggle it from System VPN menu.';
          return true;
        }
      }
      _statusMessage =
          'Exported profile to ${conf?.path ?? "MagicBrowser/VPN"}. Install wireguard-tools or NetworkManager to activate.';
      return false;
    }

    if (Platform.isIOS) {
      final conf = await _writeWireGuardConfigFile();
      _statusMessage =
          'iOS full-system VPN requires NEPacketTunnelProvider capability in Xcode. Profile saved to: ${conf?.path ?? "App Documents"}';
      return false;
    }

    _statusMessage = 'System-wide VPN is not supported on this platform.';
    return false;
  }

  Future<void> _clearBrowserProxy() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final supported = await WebViewFeature.isFeatureSupported(
          WebViewFeature.PROXY_OVERRIDE,
        );
        if (supported) {
          await ProxyController.instance().clearProxyOverride();
        }
      } catch (_) {}
    }
  }

  Future<File?> _writeWireGuardConfigFile() async {
    final raw = settings.vpnWireGuardConfig.trim();
    if (raw.isEmpty) return null;
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${baseDir.path}/MagicBrowser/VPN');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File('${dir.path}/magic_browser.conf');
    await file.writeAsString(raw);
    return file;
  }

  Future<File?> exportConfigFile() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${baseDir.path}/MagicBrowser/VPN');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    if (activeProtocol == VpnProtocol.wireguard &&
        settings.vpnWireGuardConfig.trim().isNotEmpty) {
      final f = File('${dir.path}/magic_browser_wireguard.conf');
      await f.writeAsString(settings.vpnWireGuardConfig.trim());
      return f;
    }
    final f = File('${dir.path}/magic_browser_proxy.txt');
    await f.writeAsString(
      'protocol=${settings.vpnProtocol}\n'
      'scope=${settings.vpnScope}\n'
      'host=${settings.vpnProxyHost}\n'
      'port=${settings.vpnProxyPort}\n'
      'dns=${settings.vpnDns}\n'
      'killSwitch=${settings.vpnKillSwitch}\n',
    );
    return f;
  }

  Future<bool> _commandExists(String cmd) async {
    try {
      final checker = Platform.isWindows ? 'where' : 'which';
      final res = await Process.run(checker, [cmd]);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
