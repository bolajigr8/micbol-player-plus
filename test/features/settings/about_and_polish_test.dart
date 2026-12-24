import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/services/router.dart';
import 'package:micbol_player/core/services/routes.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/settings/screens/privacy_screen.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_editor.dart';
import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

Future<(ProviderContainer, FakeClipMaker)> _pump(WidgetTester tester, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final maker = FakeClipMaker();
  final picker = FakeMediaPicker()
    ..next = const [PickedMedia(uri: 'content://media/talk', name: 'Talk.mp3', durationMs: 600000)];
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(audio: [row(1, 'Alpha')]),
      ),
      ...playerOverrides(engine: FakeEngine()),
      ...editorOverrides(waves: FakeWaveformSource(), player: FakeEditorPlayer(), maker: maker),
      filePickerProvider.overrideWithValue(picker),
      appVersionProvider.overrideWith((_) async => '1.2.3'),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return (container, maker);
}

Future<void> _openSettings(WidgetTester tester, ProviderContainer c) async {
  unawaited(c.read(routerProvider).push(AppRoutes.settings));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('About shows the version, Privacy and Licences open', (tester) async {
    final (c, _) = await _pump(tester);
    await _openSettings(tester, c);
    await _scrollTo(tester, find.text(AppStrings.licencesTitle));
    expect(find.text('${AppStrings.appName} · ${AppStrings.versionLabel('1.2.3')}'), findsOneWidget);
    await tester.tap(find.text(AppStrings.privacyTitle));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyScreen), findsOneWidget);
    expect(find.text(AppStrings.privacyIntro), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.licencesTitle));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('the Save screen remembers the last quality', (tester) async {
    final (c, maker) = await _pump(tester, prefs: {StorageKey.editorQuality.key: 'high'});
    c.read(routerProvider).go(AppRoutes.cut);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.chooseFileToCut));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.otherFiles));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.qualityNormal));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, AppStrings.save).last;
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();
    expect(maker.lastQuality, ExportQuality.normal);
    expect(c.read(storageServiceProvider).getString(StorageKey.editorQuality), 'normal');
    maker.events.add(const MakeFailed(MakeProblem.cancelled));
    await tester.pumpAndSettle();
  });

  for (final screen in [AppStrings.tabCut, 'settings', 'privacy']) {
    testWidgets('$screen fits a small phone (320 x 640) with big text', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final (c, _) = await _pump(tester);
      final router = c.read(routerProvider);
      if (screen == AppStrings.tabCut) {
        await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(AppStrings.tabCut)));
      } else {
        unawaited(router.push(screen == 'settings' ? AppRoutes.settings : AppRoutes.privacy));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
