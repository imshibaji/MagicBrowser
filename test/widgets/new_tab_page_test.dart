import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:magic_browser/screens/new_tab_page.dart';
import 'package:magic_browser/services/browser_storage_service.dart';

void main() {
  Widget wrapPage({
    bool isIncognito = false,
    bool isDesktop = false,
    bool adBlockEnabled = true,
    int totalBlockedAds = 42,
    List<BookmarkItem> bookmarks = const [],
    ValueChanged<String>? onSearchOrNavigate,
    VoidCallback? onAddShortcut,
    VoidCallback? onToggleShields,
    VoidCallback? onOpenDownloads,
    VoidCallback? onOpenConverter,
    VoidCallback? onOpenIncognito,
    VoidCallback? onOpenSettings,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: NewTabPage(
          isIncognito: isIncognito,
          isDesktop: isDesktop,
          totalBlockedAds: totalBlockedAds,
          adBlockEnabled: adBlockEnabled,
          bookmarks: bookmarks,
          onSearchOrNavigate: onSearchOrNavigate ?? (_) {},
          onAddShortcut: onAddShortcut ?? () {},
          onToggleShields: onToggleShields ?? () {},
          onOpenDownloads: onOpenDownloads ?? () {},
          onOpenConverter: onOpenConverter ?? () {},
          onOpenIncognito: onOpenIncognito ?? () {},
          onOpenSettings: onOpenSettings ?? () {},
        ),
      ),
    );
  }

  group('NewTabPage widget tests', () {
    testWidgets('renders mobile normal mode with search bar and stats', (tester) async {
      await tester.pumpWidget(wrapPage(isDesktop: false, isIncognito: false));
      expect(find.byType(TextField), findsOneWidget);
      expect(find.textContaining('42'), findsWidgets);
    });

    testWidgets('renders desktop incognito mode without crashing', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrapPage(isDesktop: true, isIncognito: true));
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('submitting search bar invokes onSearchOrNavigate', (tester) async {
      String? captured;
      await tester.pumpWidget(
        wrapPage(onSearchOrNavigate: (val) => captured = val),
      );
      await tester.enterText(find.byType(TextField), 'flutter testing');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(captured, 'flutter testing');
    });

    testWidgets('renders custom bookmark shortcut tiles', (tester) async {
      final bookmarks = [
        BookmarkItem(title: 'Docs', url: 'https://flutter.dev'),
      ];
      await tester.pumpWidget(wrapPage(bookmarks: bookmarks));
      expect(find.text('Docs'), findsOneWidget);
    });
  });
}
