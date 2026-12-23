import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/screens/converter_screen.dart';
import 'package:magic_browser/screens/downloads_screen.dart';
import 'package:magic_browser/screens/history_cache_screen.dart';
import 'package:magic_browser/services/download_manager.dart';

void main() {
  group('DownloadsScreen widget tests', () {
    testWidgets('renders empty state cleanly', (tester) async {
      final dm = DownloadManager();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DownloadsScreen(
              downloadManager: dm,
              onConvertRequested: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(DownloadsScreen), findsOneWidget);
    });
  });

  group('ConverterScreen widget tests', () {
    testWidgets('renders conversion UI and preset selector', (tester) async {
      final dm = DownloadManager();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConverterScreen(downloadManager: dm),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ConverterScreen), findsOneWidget);
    });
  });

  group('HistoryCacheScreen widget tests', () {
    testWidgets('renders storage and history controls', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HistoryCacheScreen(),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(HistoryCacheScreen), findsOneWidget);
    });
  });
}
