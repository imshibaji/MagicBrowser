import 'package:flutter/material.dart';

import 'config/app_meta.dart';
import 'screens/home_shell.dart';
import 'services/browser_settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = BrowserSettingsService();
  await settings.load();
  runApp(MagicBrowserApp(settings: settings));
}

class MagicBrowserApp extends StatelessWidget {
  final BrowserSettingsService settings;

  const MagicBrowserApp({super.key, required this.settings});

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
          home: HomeShell(settings: settings),
        );
      },
    );
  }
}
