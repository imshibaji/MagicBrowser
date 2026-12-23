import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/screens/settings_screen.dart';
import 'package:magic_browser/screens/vpn_screen.dart';
import 'package:magic_browser/services/browser_settings_service.dart';
import 'package:magic_browser/services/vpn_service.dart';

void main() {
  group('SettingsScreen widget tests', () {
    testWidgets('renders major settings sections and shields header', (tester) async {
      final settings = BrowserSettingsService();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsScreen(settings: settings),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('APPEARANCE (DAY / NIGHT)'), findsOneWidget);
      expect(find.text('BACKGROUND PLAY & PIP'), findsOneWidget);
      expect(find.text('MAGIC VPN (BROWSER-ONLY / FULL SYSTEM)'), findsOneWidget);
    });
  });

  group('VpnScreen widget tests', () {
    testWidgets('renders VPN scope selector and controls', (tester) async {
      final settings = BrowserSettingsService();
      final vpn = VpnService(settings: settings);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VpnScreen(settings: settings, vpnService: vpn),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Magic VPN'), findsOneWidget);
      expect(find.byType(SegmentedButton<VpnScope>), findsOneWidget);
      expect(find.text('Browser Only'), findsWidgets);
      expect(find.text('Full System'), findsOneWidget);
    });
  });
}
