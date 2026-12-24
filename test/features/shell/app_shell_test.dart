import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/edition.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/library/screens/choose_file_screen.dart';
import 'package:micbol_player/features/library/screens/search_screen.dart';
import 'package:micbol_player/features/notes/screens/notes_guide_screen.dart';
import 'package:micbol_player/features/notes/screens/notes_screen.dart';
import 'package:micbol_player/features/settings/screens/background_help_screen.dart';
import 'package:micbol_player/features/settings/screens/privacy_screen.dart';
import 'package:micbol_player/features/settings/screens/settings_screen.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:micbol_player/providers/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

Future<ProviderContainer> _pumpApp(WidgetTester tester, [Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(permissions: FakeMediaPermissions(), channel: FakeMediaLibraryChannel()),
      ...playerOverrides(engine: FakeEngine()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return container;
}

final Finder _menuList = find.descendant(of: find.byType(Drawer), matching: find.byType(Scrollable)).first;

/// Brings a menu line fully into view (not under the header), then taps it.
Future<void> _tapMenu(WidgetTester tester, String text) async {
  final line = find.descendant(of: find.byType(Drawer), matching: find.text(text)); // not the dock's "Music"
  await tester.scrollUntilVisible(line, 100, scrollable: _menuList);
  await tester.ensureVisible(line);
  await tester.pumpAndSettle();
  await tester.tap(line);
}

void main() {
  testWidgets('opens on Home with the four tabs', (tester) async {
    await _pumpApp(tester);
    expect(find.text(AppStrings.homeEmptyTitle), findsOneWidget);
    for (final tab in [AppStrings.tabHome, AppStrings.tabMusic, AppStrings.tabVideos, AppStrings.tabCut]) {
      expect(find.descendant(of: find.byType(AppTabBar), matching: find.text(tab)), findsOneWidget);
    }
  });

  testWidgets('each tab opens its screen', (tester) async {
    await _pumpApp(tester);
    final cases = {
      // Before access is given, Music and Videos explain why they need it (S2).
      AppStrings.tabMusic: AppStrings.musicAccessTitle,
      AppStrings.tabVideos: AppStrings.videoAccessTitle,
      AppStrings.tabCut: AppStrings.cutEmptyTitle,
      AppStrings.tabHome: AppStrings.homeEmptyTitle,
    };
    for (final entry in cases.entries) {
      await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(entry.key)));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget, reason: '${entry.key} tab');
    }
  });

  testWidgets('settings: choosing a look changes the theme and is remembered', (tester) async {
    final container = await _pumpApp(tester);
    expect(container.read(themeSettingsProvider).mode, ThemeMode.system);

    await tester.tap(find.byTooltip(AppStrings.moreOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.settings));
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.lookDark));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingsProvider).mode, ThemeMode.dark);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode, ThemeMode.dark);

    await tester.tap(find.text(AppStrings.pureBlack));
    await tester.pumpAndSettle();
    expect(container.read(themeSettingsProvider).pureBlack, isTrue);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.darkTheme!.scaffoldBackgroundColor, const Color(0xFF000000));

    final prefs = container.read(sharedPreferencesProvider);
    expect(prefs.getString(StorageKey.themeChoice.key), 'dark');
    expect(prefs.getBool(StorageKey.pureBlack.key), isTrue);
  });

  testWidgets('a saved look is used on the next start', (tester) async {
    final container = await _pumpApp(tester, {StorageKey.themeChoice.key: 'light'});
    expect(container.read(themeSettingsProvider).mode, ThemeMode.light);
  });

  testWidgets('the dock tells screen readers which tab is chosen', (tester) async {
    await _pumpApp(tester);
    final handle = tester.ensureSemantics();
    expect(
      tester.getSemantics(
        find.descendant(of: find.byType(AppTabBar), matching: find.bySemanticsLabel(AppStrings.tabHome)),
      ),
      matchesSemantics(
        label: AppStrings.tabHome,
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.text(AppStrings.tabCut));
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(
        find.descendant(of: find.byType(AppTabBar), matching: find.bySemanticsLabel(AppStrings.tabCut)),
      ),
      matchesSemantics(
        label: AppStrings.tabCut,
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the dock fits a small phone (320 wide) and big text without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpApp(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(AppTabBar), findsOneWidget);
  });

  testWidgets('the side menu (☰) opens every part of the app (round 4)', (tester) async {
    await _pumpApp(tester);
    await tester.tap(find.byTooltip(AppStrings.menuOpen));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.menuTagline), findsOneWidget);
    for (final item in [
      AppStrings.menuSearchMusic,
      AppStrings.menuCutAudio,
      AppStrings.menuNotes,
      AppStrings.settings,
      AppStrings.privacyTitle,
    ]) {
      await tester.scrollUntilVisible(find.text(item), 100, scrollable: _menuList);
      expect(find.text(item), findsOneWidget);
    }

    // A tab: the menu closes and the tab opens.
    await _tapMenu(tester, AppStrings.menuMyClips);
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.cutEmptyTitle), findsOneWidget);
    expect(find.text(AppStrings.menuTagline), findsNothing);

    // A full screen: Settings opens above the tabs, with a back arrow (no ☰ there).
    await tester.tap(find.byTooltip(AppStrings.menuOpen));
    await tester.pumpAndSettle();
    await _tapMenu(tester, AppStrings.settings);
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.byTooltip(AppStrings.menuOpen), findsNothing);
  });

  testWidgets('the side menu fits a small phone with big text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pumpApp(tester);
    await tester.tap(find.byTooltip(AppStrings.menuOpen));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('every line of the side menu opens its page, and back returns to the tabs', (tester) async {
    await _pumpApp(tester);
    final pages = <String, Type>{
      AppStrings.menuSearchMusic: SearchScreen,
      AppStrings.menuSearchVideos: SearchScreen,
      AppStrings.menuCutAudio: ChooseFileScreen,
      AppStrings.menuNotes: NotesScreen,
      AppStrings.menuNotesGuide: NotesGuideScreen,
      AppStrings.settings: SettingsScreen,
      AppStrings.keepPlayingTitle: BackgroundHelpScreen,
      AppStrings.privacyTitle: PrivacyScreen,
    };
    for (final entry in pages.entries) {
      await tester.tap(find.byTooltip(AppStrings.menuOpen));
      await tester.pumpAndSettle();
      await _tapMenu(tester, entry.key);
      // (Notes looks for the voice files on the disk, which never answers under the test clock: no pumpAndSettle.)
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(entry.value), findsOneWidget, reason: entry.key);
      expect(find.byType(Drawer), findsNothing, reason: '${entry.key}: the menu closed');
      await tester.pageBack();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byTooltip(AppStrings.menuOpen), findsOneWidget, reason: '${entry.key}: back on the tabs');
    }
  });

  testWidgets('each tab line of the menu opens its tab and shows it as chosen', (tester) async {
    await _pumpApp(tester);
    final tabs = {
      AppStrings.tabMusic: AppStrings.musicAccessTitle,
      AppStrings.tabVideos: AppStrings.videoAccessTitle,
      AppStrings.menuMyClips: AppStrings.cutEmptyTitle,
      AppStrings.tabHome: AppStrings.homeEmptyTitle,
    };
    for (final entry in tabs.entries) {
      await tester.tap(find.byTooltip(AppStrings.menuOpen));
      await tester.pumpAndSettle();
      await _tapMenu(tester, entry.key);
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget, reason: entry.key);
    }
  });

  testWidgets('swiping from the left edge opens the menu', (tester) async {
    await _pumpApp(tester);
    await tester.dragFrom(const Offset(2, 300), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
  });

  testWidgets('the side menu in dark look and on a sideways phone has no overflow', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await _pumpApp(tester, {StorageKey.themeChoice.key: 'dark'});
    expect(container.read(themeSettingsProvider).mode, ThemeMode.dark);
    await tester.tap(find.byTooltip(AppStrings.menuOpen));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(_menuList, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.privacyTitle), findsOneWidget, reason: 'the last line can be reached');
  });

  testWidgets('Google Play edition (D-40): no downloader in the menu, no downloader page', (tester) async {
    expect(isPlus, isFalse, reason: 'tests and the default build are the Google Play edition');
    await _pumpApp(tester);
    await tester.tap(find.byTooltip(AppStrings.menuOpen));
    await tester.pumpAndSettle();
    // The Play section (where Plus has the line) is at the top, so it is built now.
    expect(find.descendant(of: find.byType(Drawer), matching: find.text(AppStrings.menuSearchMusic)), findsOneWidget);
    expect(find.text(AppStrings.dlTitle), findsNothing);
  });
}
