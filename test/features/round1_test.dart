import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/core/platform/deleter_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/platform/video_window_channel.dart';
import 'package:micbol_player/core/services/router.dart';
import 'package:micbol_player/core/services/screen_rotation.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/home/screens/home_screen.dart';
import 'package:micbol_player/features/library/data/library_rules.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/library/providers/library_providers.dart';
import 'package:micbol_player/features/player/data/player_rules.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/player/services/audio_handler.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:micbol_player/features/video/providers/video_session.dart';
import 'package:micbol_player/features/video/screens/video_player_screen.dart';
import 'package:micbol_player/features/welcome/welcome_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/fake_library.dart';
import '../helpers/fake_player.dart';
import '../helpers/fake_video.dart';

/// Pretend delete: records what was asked; [answer] = what Android's question returns.
class FakeDeleter implements DeleterChannel {
  bool supported = true;
  DeleteResult answer = DeleteResult.deleted;
  final List<String> deleted = [];

  @override
  Future<bool> canDelete() async => supported;

  @override
  Future<DeleteResult> delete(List<String> uris) async {
    if (answer == DeleteResult.deleted) deleted.addAll(uris);
    return answer;
  }
}

class _App {
  _App(this.container, this.db, this.permissions, this.deleter, this.video, this.handler);

  final ProviderContainer container;
  final AppDatabase db;
  final FakeMediaPermissions permissions;
  final FakeDeleter deleter;
  final FakeVideoEngine video;
  final MicbolAudioHandler handler;
}

const _camera = 'DCIM/Camera/';
const _whatsapp = 'WhatsApp/Media/WhatsApp Video/';

String _videoUri(int id) => 'content://media/external/video/media/$id';

Future<_App> _pump(
  WidgetTester tester, {
  bool welcome = false,
  LibraryAccess access = LibraryAccess.granted,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final db = testDatabase();
  final permissions = FakeMediaPermissions(audio: access, video: access);
  final deleter = FakeDeleter();
  final video = FakeVideoEngine();
  final handler = MicbolAudioHandler();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: permissions,
        channel: FakeMediaLibraryChannel(
          audio: [row(1, 'Song one')],
          video: [
            row(10, 'Arrival', kind: 'video', folder: _camera, durationMs: 120000),
            row(11, 'Birthday', kind: 'video', folder: _camera, durationMs: 1800000),
            row(20, 'Funny clip', kind: 'video', folder: _whatsapp, durationMs: 40000),
          ],
        ),
        database: db,
        welcome: welcome,
      ),
      ...playerOverrides(engine: FakeEngine(), video: video),
      deleterProvider.overrideWithValue(deleter),
      audioHandlerProvider.overrideWithValue(handler),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, db, permissions, deleter, video, handler);
}

/// Short messages: show animation, about 2 s on screen, hide animation.
Future<void> _letMessageGo(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  group('rules', () {
    test('every video remembers its place; short clips too; the end counts as watched', () {
      const clip = Duration(seconds: 40);
      expect(VideoResumeRules.shouldSave(const Duration(seconds: 20), clip), isTrue);
      expect(VideoResumeRules.shouldSave(const Duration(seconds: 3), clip), isFalse, reason: 'just started');
      expect(VideoResumeRules.shouldSave(const Duration(seconds: 39), clip), isFalse, reason: 'watched to the end');
      expect(VideoResumeRules.startFrom(const Duration(seconds: 20), clip), const Duration(seconds: 18));
      expect(VideoResumeRules.progress(const Duration(seconds: 20), clip), 0.5);
      expect(VideoResumeRules.progress(null, clip), isNull);
      const film = Duration(hours: 2);
      expect(VideoResumeRules.isFinished(const Duration(hours: 2) - const Duration(seconds: 19), film), isTrue);
      expect(VideoResumeRules.isFinished(const Duration(hours: 1), film), isFalse);
    });

    test('video folders: the most recently opened come first', () {
      final visits = addVisit(addVisit(const [], 'A/'), 'B/');
      expect(visits, ['B/', 'A/']);
      expect(addVisit(visits, 'A/'), ['A/', 'B/'], reason: 'opened again → first again');
      expect(addVisit(List.generate(30, (i) => '$i/'), 'new/'), hasLength(30));
    });

    test('bookmark button: "on" when a bookmark is within 5 seconds', () {
      final marks = {1: const Duration(seconds: 60), 2: const Duration(seconds: 200)};
      expect(bookmarkNearby(marks, const Duration(seconds: 63)), 1);
      expect(bookmarkNearby(marks, const Duration(seconds: 100)), isNull);
      expect(bookmarkNearby(marks, const Duration(seconds: 196)), 2);
    });
  });

  testWidgets('a file address from another app never shows "Page Not Found" — it goes Home', (tester) async {
    final app = await _pump(tester);
    app.container.read(routerProvider).go('content://media/external/video/media/228619');
    await tester.pumpAndSettle();
    expect(find.textContaining('Page Not Found'), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('first start: welcome screen, then Android is asked for music + video access at once', (tester) async {
    final app = await _pump(tester, welcome: true, access: LibraryAccess.needsAsk);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text(AppStrings.welcomeTitle), findsOneWidget);
    expect(find.byType(AppTabBar), findsNothing);

    await tester.scrollUntilVisible(find.text(AppStrings.getStarted), 200);
    await tester.tap(find.text(AppStrings.getStarted));
    await tester.pumpAndSettle();
    expect(app.permissions.calls, containsAllInOrder(['request:audio', 'request:video']));
    expect(app.container.read(storageServiceProvider).getBool(StorageKey.welcomeSeen), isTrue);
    expect(find.byType(WelcomeScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('welcome fits a small phone with big text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, welcome: true, access: LibraryAccess.needsAsk);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text(AppStrings.getStarted), 200);
    expect(find.text(AppStrings.getStarted), findsOneWidget);
  });

  testWidgets('videos: a started video shows its progress bar; the folder watched last comes first', (tester) async {
    final app = await _pump(tester);
    await app.db.saveResumePoint(
      QueueItem(uri: _videoUri(11), title: 'Birthday', durationMs: 1800000, isVideo: true),
      const Duration(minutes: 15),
      const Duration(minutes: 30),
    );
    await _tab(tester, AppStrings.tabVideos);
    // Sorted by name at first: Camera, then WhatsApp Video.
    expect(tester.getTopLeft(find.text('Camera')).dy, lessThan(tester.getTopLeft(find.text('WhatsApp Video')).dy));

    await tester.tap(find.text('WhatsApp Video'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Camera')).dy,
      lessThan(tester.getTopLeft(find.text('WhatsApp Video')).dy),
      reason: 'only opening a folder does not move it (phone test 3)',
    );

    // Watching a video there for 10 seconds does; jumps from seeking don't count.
    await tester.tap(find.text('WhatsApp Video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Funny clip'));
    await tester.pumpAndSettle();
    app.video.emitPlaying(true);
    for (final s in [0, 1, 2, 20, 21, 22, 23, 24]) {
      app.video.emitPosition(Duration(seconds: s));
    }
    await tester.pumpAndSettle();
    expect(app.container.read(videoFolderVisitsProvider), isEmpty, reason: 'only 6 seconds played');
    for (var s = 25; s <= 30; s++) {
      app.video.emitPosition(Duration(seconds: s));
    }
    await tester.pumpAndSettle();
    expect(app.container.read(videoFolderVisitsProvider), [_whatsapp]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('WhatsApp Video')).dy,
      lessThan(tester.getTopLeft(find.text('Camera')).dy),
      reason: 'the folder watched last moves to the top',
    );

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    final bars = tester
        .widgetList<LinearProgressIndicator>(
          find.descendant(of: find.byType(ListView), matching: find.byType(LinearProgressIndicator)),
        )
        .toList();
    expect(bars, hasLength(1), reason: 'only the started video has a bar');
    expect(bars.single.value, 0.5);
  });

  testWidgets('video ⋮ in the list: Details, Favourites, Delete (asks first; Android asks too)', (tester) async {
    final app = await _pump(tester);
    await _tab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Arrival'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.details));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.detailLength), findsOneWidget);
    expect(find.text('2:00'), findsWidgets);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Arrival'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.addToFavourites));
    await tester.pumpAndSettle();
    expect(await app.db.isFavourite(_videoUri(10)), isTrue);
    await _letMessageGo(tester);

    // Delete, but say "Cancel" in our question: nothing happens.
    await tester.longPress(find.text('Arrival'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.delete));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.deleteVideoTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();
    expect(app.deleter.deleted, isEmpty);

    // Delete for real.
    await tester.longPress(find.text('Arrival'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.delete));
    await tester.pumpAndSettle();
    expect(app.deleter.deleted, [_videoUri(10)]);
    expect(find.text(AppStrings.deleted), findsOneWidget);
    expect(await app.db.isFavourite(_videoUri(10)), isFalse, reason: 'taken out of Favourites');
  });

  testWidgets('Delete on Android 7–9 explains instead of asking', (tester) async {
    final app = await _pump(tester);
    app.deleter.supported = false;
    await _tab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Arrival'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.delete));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.deleteVideoTitle), findsNothing);
    expect(find.text(AppStrings.deleteNotOnThisPhone), findsOneWidget);
    expect(app.deleter.deleted, isEmpty);
  });

  testWidgets('Playlists tab: a video in a playlist opens in the video player', (tester) async {
    final app = await _pump(tester);
    final id = await app.db.createPlaylist('Family');
    await app.db.addToPlaylist(id, [
      QueueItem(uri: _videoUri(11), title: 'Birthday', durationMs: 1800000, isVideo: true),
    ]);
    await _tab(tester, AppStrings.tabPlaylists);
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('${AppStrings.itemCount(1)} · 30:00'), findsOneWidget);
    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Birthday'));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(app.video.opened.single.title, 'Birthday');
  });

  testWidgets('lock screen: the playing video is shown there and its buttons control it; music gets it back', (
    tester,
  ) async {
    final app = await _pump(tester);
    await _tab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Birthday'));
    await tester.pumpAndSettle();
    app.video.emitDuration(const Duration(minutes: 30));
    app.video.emitPlaying(true);
    await tester.pumpAndSettle();

    expect(app.handler.videoOwnsSession, isTrue);
    expect(app.handler.mediaItem.value?.title, 'Birthday');
    expect(app.handler.mediaItem.value?.duration, const Duration(minutes: 30), reason: 'the progress bar needs it');
    expect(app.handler.playbackState.value.playing, isTrue);

    await app.handler.pause(); // the lock-screen pause button
    await tester.pumpAndSettle();
    expect(app.video.calls.last, 'pause');
    expect(app.handler.playbackState.value.playing, isFalse);

    final session = app.container.read(videoSessionProvider.notifier);
    unawaited(session.close());
    await tester.pumpAndSettle();
    expect(app.handler.videoOwnsSession, isFalse);
    expect(app.handler.mediaItem.value, isNull, reason: 'no music was playing');
  });

  testWidgets('lock screen: the bar jumps to the saved place of a video that continues', (tester) async {
    final app = await _pump(tester);
    await _tab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Birthday'));
    await tester.pumpAndSettle();
    app.video.emitDuration(const Duration(minutes: 30));
    app.video.emitPlaying(true);
    await tester.pumpAndSettle();
    expect(app.handler.playbackState.value.updatePosition, Duration.zero);

    app.video.emitPosition(const Duration(minutes: 10)); // the engine reached the saved place
    await tester.pumpAndSettle();
    expect(app.handler.playbackState.value.updatePosition, const Duration(minutes: 10));
  });

  test('normal pages stay upright on phones, tablets may turn', () {
    expect(pageRotation(const Size(384, 832)), RotationMode.upright);
    expect(pageRotation(const Size(832, 384)), RotationMode.upright, reason: 'phone held sideways');
    expect(pageRotation(const Size(800, 1280)), RotationMode.any);
  });

  testWidgets('a landscape video, then back to normal pages: upright again, also after minimising', (tester) async {
    tester.view.display
      ..devicePixelRatio = 1
      ..size = const Size(384, 832);
    addTearDown(tester.view.display.reset);
    const sideways = RotationMode.landscape;
    const upright = RotationMode.upright;
    Future<void> minimiseAndReturn() async {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
    }

    final app = await _pump(tester);
    final asked = (app.container.read(videoWindowProvider) as FakeVideoWindow).rotations;
    expect(asked.last, upright, reason: 'from the start of the app');
    await _tab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Birthday'));
    await tester.pumpAndSettle();
    app.video.emitSize(const Size(1920, 1080));
    await tester.pumpAndSettle();
    expect(asked.last, RotationMode.portrait, reason: 'every video opens upright (phone test 3)');
    await tester.tap(find.text(AppStrings.rotate));
    await tester.pumpAndSettle();
    expect(asked.last, sideways, reason: 'Rotate turns it');

    asked.clear();
    await minimiseAndReturn();
    expect(asked, [sideways], reason: 'still in the video: it stays sideways');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(asked.last, upright);

    asked.clear();
    await minimiseAndReturn();
    expect(asked, [upright], reason: 'asked again, in case Android missed it while minimised');
  });
}
