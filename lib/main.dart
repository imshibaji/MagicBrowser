import 'package:flutter/material.dart';

import 'config/app_meta.dart';
import 'screens/home_shell.dart';
import 'services/browser_settings_service.dart';
import 'services/vpn_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = BrowserSettingsService();
  final vpnService = VpnService(settings: settings);
  runApp(MagicBrowserApp(settings: settings, vpnService: vpnService));
  settings.load().then((_) async {
    await vpnService.syncNativeStatus();
    if (settings.vpnAutoConnect && vpnService.hasValidConfiguration) {
      await vpnService.connect();
    }
  });
}

class MagicBrowserApp extends StatelessWidget {
  final BrowserSettingsService settings;
  final VpnService vpnService;

  const MagicBrowserApp({
    super.key,
    required this.settings,
    required this.vpnService,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return MaterialApp(
          title: AppMeta.appName,
          debugShowCheckedModeBanner: false,
          themeMode: settings.themeMode,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFFF5500),
              brightness: Brightness.light,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF7C4DFF),
              brightness: Brightness.dark,
            ),
            useMaterial3: true,
          ),
          home: HomeShell(settings: settings, vpnService: vpnService),
        );
      },
    );
  }
}
