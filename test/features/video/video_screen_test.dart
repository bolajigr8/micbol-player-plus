import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/home/screens/home_screen.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:micbol_player/features/video/data/video_rules.dart';
import 'package:micbol_player/features/video/providers/video_session.dart';
import 'package:micbol_player/features/video/screens/video_player_screen.dart';
import 'package:micbol_player/features/video/services/video_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';
import '../../helpers/fake_video.dart';

class _App {
  _App(this.container, this.music, this.video, this.window, this.picker, this.db);

  final ProviderContainer container;
  final FakeEngine music;
  final FakeVideoEngine video;
  final FakeVideoWindow window;
  final FakeSubtitlePicker picker;
  final AppDatabase db;

  VideoSessionState get state => container.read(videoSessionProvider);
}

Future<_App> _pump(WidgetTester tester, {bool pip = true, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final music = FakeEngine();
  final video = FakeVideoEngine();
  final window = FakeVideoWindow(pip: pip);
  final picker = FakeSubtitlePicker();
  final db = testDatabase();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted, video: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(
          audio: [row(1, 'Song one')],
          video: [
            row(10, 'Arrival', kind: 'video', folder: 'DCIM/Camera/', durationMs: 120000),
            row(11, 'Birthday', kind: 'video', folder: 'DCIM/Camera/', durationMs: 1800000),
            row(12, 'Cake', kind: 'video', folder: 'DCIM/Camera/', durationMs: 60000),
          ],
        ),
        database: db,
      ),
      ...playerOverrides(engine: music, video: video, window: window),
      filePickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, music, video, window, picker, db);
}

/// Videos → Camera → [title].
Future<void> _openVideo(WidgetTester tester, String title) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(AppStrings.tabVideos)));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Camera'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

Future<void> _showControls(WidgetTester tester) async {
  if (find.byTooltip(AppStrings.back).hitTestable().evaluate().isEmpty) {
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 400)); // past the double-tap wait
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('opens with the folder as the list; next / previous; back closes and gives brightness back', (
    tester,
  ) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');

    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(app.video.opened.single.title, 'Arrival');
    expect(app.state.items.map((i) => i.title), ['Arrival', 'Birthday', 'Cake']);
    expect(find.text('Arrival'), findsOneWidget);

    await tester.tap(find.byTooltip(AppStrings.nextVideo));
    await tester.pumpAndSettle();
    expect(app.video.opened.last.title, 'Birthday');

    await tester.tap(find.byTooltip(AppStrings.previousVideo));
    await tester.pumpAndSettle();
    expect(app.video.opened.last.title, 'Arrival', reason: 'just started: previous goes to the one before');

    await tester.tap(find.byTooltip(AppStrings.back));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsNothing);
    expect(app.video.stopped, isTrue);
    expect(app.window.brightnessSet, isNull, reason: 'the phone brightness is used again');
    expect(app.state.active, isFalse);
  });

  testWidgets('music pauses when a video starts', (tester) async {
    final app = await _pump(tester);
    await app.container.read(playerControllerProvider.notifier).playItems([song('Song one')], 0);
    await tester.pumpAndSettle();
    expect(app.music.isPlaying, isTrue);
    await _openVideo(tester, 'Arrival');
    expect(app.music.isPlaying, isFalse);
  });

  testWidgets('a long video remembers its place and opens there again (also from Home)', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Birthday');
    app.video.emitDuration(const Duration(minutes: 30));
    app.video.emitPosition(const Duration(minutes: 12));
    await app.container.read(videoSessionProvider.notifier).pause();
    await tester.pumpAndSettle();
    await _showControls(tester);
    await tester.tap(find.byTooltip(AppStrings.back));
    await tester.pumpAndSettle();

    // Database streams need the real clock (the test clock would wait forever).
    final saved = (await tester.runAsync(() => app.db.watchResumePoints().first))!;
    expect(saved.single.item.isVideo, isTrue);
    expect(saved.single.position, const Duration(minutes: 12));

    await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(AppStrings.tabHome)));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.continueListening), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(HomeScreen), matching: find.text('Birthday')));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(app.video.openedStarts.last, const Duration(minutes: 11, seconds: 58));
  });

  testWidgets('at the end the next video plays; after the last one, play starts it again', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Birthday');
    app.video.emitEnded();
    await tester.pumpAndSettle();
    expect(app.video.opened.last.title, 'Cake');
    app.video.emitPlaying(false);
    app.video.emitEnded();
    await tester.pumpAndSettle();
    expect(app.state.ended, isTrue);
    await _showControls(tester);
    await tester.tap(find.byTooltip(AppStrings.play));
    await tester.pumpAndSettle();
    expect(app.video.calls, containsAllInOrder(['seek 0', 'play']));
  });

  testWidgets('lock hides the controls and blocks touches until unlocked', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');
    await tester.tap(find.text(AppStrings.lock));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.screenLocked), findsOneWidget);
    expect(find.byTooltip(AppStrings.back).hitTestable(), findsNothing);

    // Double-tap on the right while locked: nothing happens.
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(700, 300));
    await tester.pumpAndSettle();
    expect(app.video.calls.where((c) => c.startsWith('seek')), isEmpty);

    if (find.byTooltip(AppStrings.unlock).evaluate().isEmpty) {
      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip(AppStrings.unlock));
    await tester.pumpAndSettle();
    expect(find.byTooltip(AppStrings.back).hitTestable(), findsOneWidget);
  });

  testWidgets('double-tap right / left skips 10 s; swipe on the right changes the volume', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Birthday');
    app.video.emitDuration(const Duration(minutes: 30));
    app.video.positionNow = const Duration(minutes: 5);

    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(700, 300));
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'seek 310');

    await tester.tapAt(const Offset(100, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'seek 300');

    // Right half, swipe up: louder (volume 5 of 15 → more).
    await tester.dragFrom(const Offset(650, 450), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(app.window.volumeIndex, greaterThan(5));

    // A swipe that starts at the very edge is left to Android's Back gesture.
    final before = app.window.volumeIndex;
    await tester.dragFrom(const Offset(795, 450), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(app.window.volumeIndex, before);
  });

  testWidgets('swipes can be switched off in Settings', (tester) async {
    final app = await _pump(
      tester,
      prefs: {StorageKey.videoSwipeLevels.key: false, StorageKey.videoDoubleTap.key: false},
    );
    await _openVideo(tester, 'Birthday');
    app.video.emitDuration(const Duration(minutes: 30));
    await tester.dragFrom(const Offset(650, 450), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(app.window.volumeIndex, 5);
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(const Offset(700, 300));
    await tester.pumpAndSettle();
    expect(app.video.calls.where((c) => c.startsWith('seek')), isEmpty);
    expect(app.video.calls, contains('pause'), reason: 'double-tap without skipping = play/pause');
  });

  testWidgets('subtitles: the video\'s own tracks, a chosen file, a wrong file, timing', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');
    app.video.emitTracks(const VideoTracks(subtitles: [TrackChoice('1', 'English'), TrackChoice('2', 'French')]));
    await tester.pumpAndSettle();
    await _showControls(tester);

    await tester.tap(find.byTooltip(AppStrings.subtitles));
    await tester.pumpAndSettle();
    await tester.tap(find.text('French'));
    await tester.pumpAndSettle();
    expect(app.video.subtitle, '2');

    app.picker.next = const PickedSubtitle(name: 'notes.pdf', text: '%PDF-1.4 ...');
    await tester.tap(find.text(AppStrings.chooseSubtitleFile));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.notSubtitleFile), findsOneWidget);
    expect(app.video.subtitleText, isNull);

    app.picker.next = const PickedSubtitle(name: 'Arrival.srt', text: '1\n00:00:01,000 --> 00:00:03,000\nHello');
    await tester.tap(find.text(AppStrings.chooseSubtitleFile));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.subtitleAdded), findsOneWidget);
    expect(app.video.subtitleText, contains('Hello'));

    await tester.tap(find.text(AppStrings.subtitleLater));
    await tester.tap(find.text(AppStrings.subtitleLater));
    await tester.pumpAndSettle();
    expect(app.video.subtitleDelay, const Duration(milliseconds: 500));
    expect(find.text('+0.5 s'), findsOneWidget);

    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();
    expect(app.video.lastSubtitleScale, 1.3);
  });

  testWidgets('Fit screen chip cycles the shape; speed sheet changes speed', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');
    await tester.tap(find.text(VideoFit.fit.label));
    await tester.pumpAndSettle();
    expect(app.video.lastFit, VideoFit.fill);

    await _showControls(tester);
    await tester.tap(find.text('${AppStrings.speed} ×1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('×1.5'));
    await tester.pumpAndSettle();
    expect(app.video.speed, 1.5);
  });

  testWidgets('Play as audio: the video closes and its sound plays on from the same place', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Birthday');
    app.video.positionNow = const Duration(minutes: 4);
    await tester.tap(find.byTooltip(AppStrings.moreOptions)); // Play as audio lives in ⋮ (phone test round 1)
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.playAsAudio));
    await tester.pumpAndSettle();

    expect(find.byType(VideoPlayerScreen), findsNothing);
    expect(app.video.stopped, isTrue);
    expect(app.music.loaded?.title, 'Birthday');
    expect(app.music.loadedStart, const Duration(minutes: 4));
    expect(app.music.prepared?.title, 'Cake', reason: 'the rest of the folder follows');
    expect(find.text(AppStrings.playAsAudioDone), findsOneWidget);
  });

  testWidgets('small window: button, automatic while playing, only the picture inside it', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');
    expect(app.window.autoPip, isTrue, reason: 'a playing video → Home opens the small window');

    await tester.tap(find.byTooltip(AppStrings.smallWindow));
    await tester.pumpAndSettle();
    expect(app.window.pipEntered, 1);

    app.window.emitPip(true);
    await tester.pumpAndSettle();
    expect(find.byTooltip(AppStrings.back), findsNothing);
    app.window.emitPip(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip(AppStrings.back), findsOneWidget);

    await app.container.read(videoSessionProvider.notifier).pause();
    await tester.pumpAndSettle();
    expect(app.window.autoPip, isFalse, reason: 'paused: Home just leaves');
  });

  testWidgets('no small-window button on phones without it', (tester) async {
    await _pump(tester, pip: false);
    await _openVideo(tester, 'Arrival');
    expect(find.byTooltip(AppStrings.smallWindow), findsNothing);
  });

  testWidgets('a broken video shows one kind message', (tester) async {
    final app = await _pump(tester);
    await _openVideo(tester, 'Arrival');
    app.video
      ..emitError('vd: decode failed')
      ..emitError('ad: decode failed');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(AppStrings.videoFailed), findsNothing, reason: 'it may still play on (round 3)');
    await tester.pump(const Duration(seconds: 3)); // it didn't move: now it is told
    await tester.pump();
    expect(find.text(AppStrings.videoFailed), findsOneWidget);
    expect(app.state.errorCount, 1);
  });

  testWidgets('fits a small phone held upright (320 x 640) without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);
    await _openVideo(tester, 'Arrival');
    expect(tester.takeException(), isNull);
    expect(find.byTooltip(AppStrings.pause), findsOneWidget);
  });

  testWidgets('Settings → Video: switching off the small window is remembered and used', (tester) async {
    final app = await _pump(tester);
    await tester.tap(find.byTooltip(AppStrings.moreOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.settings));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(AppStrings.autoPip), 100);
    await tester.ensureVisible(find.text(AppStrings.autoPip));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.autoPip));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(StorageKey.videoAutoPip.key), isFalse);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _openVideo(tester, 'Arrival');
    expect(app.state.playing, isTrue);
    expect(app.window.autoPip, isFalse);
  });
}
