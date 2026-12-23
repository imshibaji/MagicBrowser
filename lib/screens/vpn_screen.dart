import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/browser_settings_service.dart';
import '../services/vpn_service.dart';

class VpnScreen extends StatefulWidget {
  final BrowserSettingsService settings;
  final VpnService vpnService;

  const VpnScreen({
    super.key,
    required this.settings,
    required this.vpnService,
  });

  @override
  State<VpnScreen> createState() => _VpnScreenState();
}

class _VpnScreenState extends State<VpnScreen> {
  late final TextEditingController _serverNameCtrl;
  late final TextEditingController _proxyHostCtrl;
  late final TextEditingController _proxyPortCtrl;
  late final TextEditingController _dnsCtrl;
  late final TextEditingController _wgConfigCtrl;

  @override
  void initState() {
    super.initState();
    _serverNameCtrl =
        TextEditingController(text: widget.settings.vpnServerName);
    _proxyHostCtrl = TextEditingController(text: widget.settings.vpnProxyHost);
    _proxyPortCtrl = TextEditingController(text: widget.settings.vpnProxyPort);
    _dnsCtrl = TextEditingController(text: widget.settings.vpnDns);
    _wgConfigCtrl =
        TextEditingController(text: widget.settings.vpnWireGuardConfig);
    widget.vpnService.syncNativeStatus();
  }

  @override
  void dispose() {
    _serverNameCtrl.dispose();
    _proxyHostCtrl.dispose();
    _proxyPortCtrl.dispose();
    _dnsCtrl.dispose();
    _wgConfigCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveFields() async {
    await widget.settings.saveVpnConfig(
      serverName: _serverNameCtrl.text.trim(),
      proxyHost: _proxyHostCtrl.text.trim(),
      proxyPort: _proxyPortCtrl.text.trim(),
      dns: _dnsCtrl.text.trim().isEmpty ? '1.1.1.1' : _dnsCtrl.text.trim(),
      wireGuardConfig: _wgConfigCtrl.text.trim(),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('VPN configuration saved')),
    );
  }

  Future<void> _exportProfile() async {
    await _saveFields();
    final file = await widget.vpnService.exportConfigFile();
    if (!mounted) return;
    if (file == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing to export yet')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: file.path));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Exported & copied path: ${file.path}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Magic VPN'),
        actions: [
          IconButton(
            tooltip: 'Export Config',
            icon: const Icon(Icons.file_download_outlined),
            onPressed: _exportProfile,
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([widget.settings, widget.vpnService]),
        builder: (context, _) {
          final vpn = widget.vpnService;
          final scope = vpn.activeScope;
          final protocol = vpn.activeProtocol;
          final connected = vpn.isConnected;
          final accentColor = connected
              ? Colors.green
              : (vpn.state == VpnConnectionState.error
                  ? Colors.orange
                  : scheme.primary);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Power Hero Card
              Card(
                elevation: 0,
                color: accentColor.withValues(alpha: 0.10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(color: accentColor.withValues(alpha: 0.35)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(56),
                        onTap: vpn.isBusy
                            ? null
                            : () async {
                                await _saveFields();
                                await vpn.toggle();
                              },
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: connected
                                ? Colors.green
                                : scheme.surfaceContainerHighest,
                            boxShadow: [
                              if (connected)
                                BoxShadow(
                                  color: Colors.green.withValues(alpha: 0.4),
                                  blurRadius: 18,
                                  spreadRadius: 3,
                                ),
                            ],
                          ),
                          child: Icon(
                            vpn.isBusy
                                ? Icons.sync
                                : Icons.power_settings_new_rounded,
                            size: 46,
                            color: connected
                                ? Colors.white
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        vpn.state.label,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: accentColor,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        vpn.statusMessage,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          Chip(
                            avatar: Icon(
                              scope == VpnScope.systemWide
                                  ? Icons.devices
                                  : Icons.public,
                              size: 16,
                            ),
                            label: Text(scope.label),
                          ),
                          Chip(
                            avatar: const Icon(Icons.vpn_lock, size: 16),
                            label: Text(protocol.label),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        vpn.platformCapabilityLabel,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Scope Selector: Browser Only vs Full System
              Text(
                'VPN Scope (Where to apply)',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              SegmentedButton<VpnScope>(
                segments: const [
                  ButtonSegment(
                    value: VpnScope.browserOnly,
                    icon: Icon(Icons.web),
                    label: Text('Browser Only'),
                  ),
                  ButtonSegment(
                    value: VpnScope.systemWide,
                    icon: Icon(Icons.phonelink_lock),
                    label: Text('Full System'),
                  ),
                ],
                selected: {scope},
                onSelectionChanged: (sel) async {
                  final next = sel.first;
                  await widget.settings.setVpnScope(next.name);
                  if (vpn.isConnected) {
                    await vpn.disconnect();
                  }
                },
              ),
              const SizedBox(height: 6),
              Text(
                scope.description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 20),

              // Protocol Selector
              Text(
                'Protocol / Tunnel Type',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<VpnProtocol>(
                value: protocol,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.hub_outlined),
                ),
                items: VpnProtocol.values
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(p.label),
                      ),
                    )
                    .toList(),
                onChanged: (v) async {
                  if (v != null) {
                    await widget.settings.setVpnProtocol(v.name);
                  }
                },
              ),
              const SizedBox(height: 16),

              // Server / Profile Config
              TextField(
                controller: _serverNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Profile / Location Label',
                  hintText: 'e.g. Singapore Fast / Office VPN',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.flag_outlined),
                ),
              ),
              const SizedBox(height: 12),

              if (protocol != VpnProtocol.wireguard) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _proxyHostCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Server Host / IP',
                          hintText: 'proxy.example.com or 127.0.0.1',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 1,
                      child: TextField(
                        controller: _proxyPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Port',
                          hintText: '1080',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ] else ...[
                TextField(
                  controller: _wgConfigCtrl,
                  maxLines: 7,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'WireGuard Configuration (.conf)',
                    hintText:
                        '[Interface]\nPrivateKey = ...\nAddress = 10.0.0.2/32\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = ...\nEndpoint = host:51820\nAllowedIPs = 0.0.0.0/0',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              TextField(
                controller: _dnsCtrl,
                decoration: const InputDecoration(
                  labelText: 'DNS Resolver',
                  hintText: '1.1.1.1 (Cloudflare) or 9.9.9.9 (Quad9)',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.dns_outlined),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: ['1.1.1.1', '9.9.9.9', '8.8.8.8']
                    .map(
                      (dns) => ActionChip(
                        label: Text(dns),
                        onPressed: () {
                          _dnsCtrl.text = dns;
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),

              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.block),
                title: const Text('Kill Switch (Block Bypass)'),
                subtitle: const Text(
                  'On Android Full-System mode, prevents apps from bypassing the VPN tunnel.',
                ),
                value: widget.settings.vpnKillSwitch,
                onChanged: widget.settings.setVpnKillSwitch,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.bolt),
                title: const Text('Auto-Connect on Startup'),
                subtitle: const Text(
                  'Restores your saved Browser-Only or Full-System VPN when launching Magic Browser.',
                ),
                value: widget.settings.vpnAutoConnect,
                onChanged: widget.settings.setVpnAutoConnect,
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _saveFields,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save VPN Settings'),
              ),
              const SizedBox(height: 20),

              // Cross-Platform Notes
              Card(
                elevation: 0,
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                child: const Padding(
                  padding: EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cross-Platform Support Matrix',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      SizedBox(height: 6),
                      Text(
                        '• Android: Full-System uses native VpnService (TUN + system consent prompt); Browser-Only uses WebView ProxyController.\n'
                        '• macOS & Linux: Full-System runs wg-quick / NetworkManager or opens System VPN Settings; Browser-Only applies to downloads & saved config.\n'
                        '• Windows: Full-System uses WireGuard CLI or opens ms-settings:network-vpn; Browser-Only applies to downloads & saved config.\n'
                        '• iOS: Export .conf profile directly; Full-System requires enabling NEPacketTunnelProvider in Xcode.',
                        style: TextStyle(fontSize: 12, height: 1.45),
                      ),
                    ],
                  ),
                ),
              ),

              if (vpn.logs.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Recent VPN Events',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: vpn.logs
                        .take(8)
                        .map(
                          (l) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(
                              l,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
