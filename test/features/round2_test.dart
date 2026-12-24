import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';
import 'package:micbol_player/features/editor/providers/editor_controller.dart';
import 'package:micbol_player/features/editor/screens/editor_screen.dart';
import 'package:micbol_player/features/editor/screens/save_screen.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/library/screens/choose_file_screen.dart';
import 'package:micbol_player/features/player/providers/last_session.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:micbol_player/features/video/providers/video_session.dart';
import 'package:micbol_player/features/video/screens/video_player_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_editor.dart';
import '../helpers/fake_library.dart';
import '../helpers/fake_player.dart';
import '../helpers/fake_video.dart';

class _App {
  _App(this.container, this.music, this.video, this.maker, this.waves);

  final ProviderContainer container;
  final FakeEngine music;
  final FakeVideoEngine video;
  final FakeClipMaker maker;
  final FakeWaveformSource waves;
}

Future<_App> _pump(WidgetTester tester, {Map<String, Object>? prefs, bool holdWave = false}) async {
  if (prefs != null) SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final music = FakeEngine();
  final video = FakeVideoEngine();
  final maker = FakeClipMaker();
  final waves = FakeWaveformSource(hold: holdWave);
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted, video: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(
          audio: [row(1, 'Song one'), row(2, 'Song two')],
          video: [
            row(10, 'Arrival', kind: 'video', folder: 'DCIM/Camera/', durationMs: 120000),
            row(11, 'Birthday', kind: 'video', folder: 'DCIM/Camera/', durationMs: 18000000),
          ],
        ),
      ),
      ...playerOverrides(engine: music, video: video),
      ...editorOverrides(waves: waves, player: FakeEditorPlayer(), maker: maker),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, music, video, maker, waves);
}

/// The app was closed and is opened again: what was saved stays.
Future<_App> _restart(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  return _pump(tester);
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> _openVideo(WidgetTester tester, String title) async {
  await _tab(tester, AppStrings.tabVideos);
  await tester.tap(find.text('Camera'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

Finder get _continueButton => find.byTooltip(AppStrings.continuePlaying);

void main() {
  group('continue where you stopped', () {
    testWidgets('music, after the app was closed: same list, same song, same place', (tester) async {
      var app = await _pump(tester, prefs: {});
      expect(_continueButton, findsNothing, reason: 'nothing played yet');
      final player = app.container.read(playerControllerProvider.notifier);
      await player.playItems([song('One'), song('Two'), song('Three')], 1);
      app.music.emitDuration(const Duration(minutes: 4));
      app.music.emitPosition(const Duration(seconds: 70));
      await player.pause();
      await tester.pumpAndSettle();
      expect(_continueButton, findsNothing, reason: 'the mini player is there');

      app = await _restart(tester);
      expect(find.text(AppStrings.continueAt('1:10')), findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      await tester.tap(_continueButton);
      await tester.pumpAndSettle();
      final state = app.container.read(playerControllerProvider);
      expect(state.current!.title, 'Two');
      expect(state.queue!.items, hasLength(3));
      expect(app.music.position, const Duration(seconds: 68));
      expect(_continueButton, findsNothing);
    });

    testWidgets('a video that was left opens in the video player again', (tester) async {
      var app = await _pump(tester, prefs: {});
      await _openVideo(tester, 'Birthday');
      app.video.emitDuration(const Duration(hours: 5));
      app.video.emitPosition(const Duration(hours: 2));
      await app.container.read(videoSessionProvider.notifier).pause();
      await tester.pumpAndSettle();

      app = await _restart(tester);
      expect(find.text(AppStrings.continueAt('2:00:00')), findsOneWidget);
      await tester.tap(_continueButton);
      await tester.pumpAndSettle();
      expect(find.byType(VideoPlayerScreen), findsOneWidget);
      expect(app.video.opened.last.title, 'Birthday');
      expect(app.video.openedStarts.last, const Duration(hours: 1, minutes: 59, seconds: 58));
    });

    testWidgets('stopped from the notification: offered; × on the mini player or on the bar: not', (tester) async {
      final app = await _pump(tester, prefs: {});
      final player = app.container.read(playerControllerProvider.notifier);
      await player.playItems([song('One')], 0);
      app.music.emitDuration(const Duration(minutes: 4));
      app.music.emitPosition(const Duration(seconds: 70));
      await player.stop();
      await tester.pumpAndSettle();
      expect(_continueButton, findsOneWidget);
      await tester.tap(find.byTooltip(AppStrings.notNow));
      await tester.pumpAndSettle();
      expect(_continueButton, findsNothing);

      await player.playItems([song('One')], 0);
      await tester.pumpAndSettle();
      await player.close();
      await tester.pumpAndSettle();
      expect(_continueButton, findsNothing);
      await _restart(tester);
      expect(_continueButton, findsNothing);
    });

    testWidgets('a list that was finished is not offered', (tester) async {
      final app = await _pump(tester, prefs: {});
      await app.container.read(playerControllerProvider.notifier).playItems([song('One')], 0);
      app.music.emitEnded();
      await tester.pumpAndSettle();
      await _restart(tester);
      expect(_continueButton, findsNothing);
    });

    testWidgets('damaged saved text is ignored', (tester) async {
      await _pump(tester, prefs: {StorageKey.lastSession.key: '{oops', StorageKey.lastPlace.key: '0|x|y'});
      expect(_continueButton, findsNothing);
    });

    testWidgets('a very long list is kept small around the song', (tester) async {
      final app = await _pump(tester, prefs: {});
      final store = app.container.read(lastSessionProvider.notifier);
      store.opened([for (var i = 0; i < 5000; i++) song('S$i')], 2500, video: false);
      store.refresh();
      final last = app.container.read(lastSessionProvider)!;
      expect(last.items.length, lessThanOrEqualTo(2 * LastSessionStore.keepAround));
      expect(last.current.title, 'S2500');
    });
  });

  group('video touch', () {
    testWidgets('hold = double speed while held; the chosen speed comes back', (tester) async {
      final app = await _pump(tester, prefs: {});
      await _openVideo(tester, 'Arrival');
      app.video.emitPlaying(true);
      await tester.pump();
      final finger = await tester.startGesture(const Offset(250, 220));
      await tester.pump(const Duration(milliseconds: 700));
      expect(app.video.speed, 2);
      expect(find.text(AppStrings.heldSpeed(2)), findsOneWidget);
      await finger.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.video.speed, 1);
      expect(find.text(AppStrings.heldSpeed(2)), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('double tap on the right, then more taps: 10, 20, 30 seconds', (tester) async {
      final app = await _pump(tester, prefs: {});
      await _openVideo(tester, 'Birthday');
      app.video.emitDuration(const Duration(hours: 5));
      app.video.emitPosition(const Duration(minutes: 10));
      await tester.pumpAndSettle();
      const right = Offset(720, 300);
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(right);
      await tester.pump();
      expect(app.video.position, const Duration(minutes: 10, seconds: 10));
      expect(find.text('+10 s'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 400));
      expect(app.video.position, greaterThanOrEqualTo(const Duration(minutes: 10, seconds: 20)));
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  });

  group('cutting', () {
    testWidgets("Choose a file to cut opens the phone's folders at once: videos, music, search, back", (tester) async {
      final app = await _pump(tester, prefs: {});
      await _tab(tester, AppStrings.tabCut);
      await tester.tap(find.text(AppStrings.chooseFileToCut));
      await tester.pumpAndSettle();
      expect(find.byType(ChooseFileScreen), findsOneWidget);
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      expect(find.text('Birthday'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Camera'), findsOneWidget, reason: 'Back leaves the folder first');

      await tester.enterText(find.byType(TextField), 'birth');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Birthday'));
      await tester.pumpAndSettle();
      expect(find.byType(ChooseFileScreen), findsNothing);
      expect(find.byType(EditorScreen), findsOneWidget);
      expect(app.container.read(editorProvider).edit.sources.single.title, 'Birthday');
    });

    testWidgets('the editor can be used before the sound is drawn; saving takes the fast way', (tester) async {
      final app = await _pump(tester, prefs: {}, holdWave: true);
      await _tab(tester, AppStrings.tabCut);
      await tester.tap(find.text(AppStrings.chooseFileToCut));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Camera'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Birthday'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 200)); // the drawing line keeps moving
      }
      final view = app.container.read(editorProvider);
      expect(view.isReady, isTrue);
      expect(view.drawing, isTrue);
      expect(find.text(AppStrings.drawingSound), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.tap(
        find.descendant(of: find.byType(SaveScreen), matching: find.widgetWithText(FilledButton, AppStrings.save)),
      );
      await tester.pump();
      expect(app.maker.lastQuality, ExportQuality.original);
      app.maker.events.add(const MakeFailed(MakeProblem.cancelled));
      await tester.pump();
    });

    test('a plain cut can be copied; fades and volume cannot', () {
      final plain = EditState.open(const EditSource(uri: 'u', title: 't', duration: Duration(hours: 5)));
      expect(plain.isPlain, isTrue);
      expect(plain.withFades(fadeIn: const Duration(seconds: 3)).isPlain, isFalse);
    });
  });
}
