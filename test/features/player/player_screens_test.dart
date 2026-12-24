import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/player/data/play_queue.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/player/screens/now_playing_screen.dart';
import 'package:micbol_player/features/player/widgets/mini_player.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

class _App {
  _App(this.container, this.engine, this.db);

  final ProviderContainer container;
  final FakeEngine engine;
  final AppDatabase db;

  PlayerController get player => container.read(playerControllerProvider.notifier);
}

Future<_App> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final engine = FakeEngine();
  final db = testDatabase();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(
          audio: [
            row(1, 'Alpha', artist: 'Ade'),
            row(2, 'Beta', artist: 'Bola'),
            row(3, 'Gamma'),
          ],
        ),
        database: db,
      ),
      ...playerOverrides(engine: engine),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, engine, db);
}

/// Only buttons on the Now playing screen (the mini player's are underneath it).
Finder _inPlayer(Finder f) => find.descendant(of: find.byType(NowPlayingScreen), matching: f);

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(tab)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('mini player → Now playing: controls work, then it closes', (tester) async {
    final app = await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    app.engine.emitDuration(const Duration(minutes: 4));
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(MiniPlayer), matching: find.text('Alpha')));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(find.text('-4:00'), findsOneWidget);

    await tester.tap(_inPlayer(find.byTooltip(AppStrings.next)));
    await tester.pumpAndSettle();
    expect(app.engine.loaded?.title, 'Beta');
    expect(find.text('Beta'), findsOneWidget);

    await tester.tap(_inPlayer(find.byTooltip(AppStrings.repeatOff)));
    await tester.pumpAndSettle();
    expect(app.container.read(playerControllerProvider).repeat, PlayRepeat.all);
    expect(find.text(AppStrings.repeatAll), findsOneWidget, reason: 'a short message says what changed');
    await _letMessageGo(tester); // the message goes away by itself
    expect(find.text(AppStrings.repeatAll), findsNothing);

    await tester.tap(_inPlayer(find.byTooltip(AppStrings.shuffleOff)));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.shuffleOn), findsOneWidget);
    await tester.tap(_inPlayer(find.byTooltip(AppStrings.shuffleOn)));
    await _letMessageGo(tester);

    await tester.ensureVisible(_inPlayer(find.text('×1')));
    await tester.pumpAndSettle();
    await tester.tap(_inPlayer(find.text('×1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('×1.5'));
    await tester.pumpAndSettle();
    expect(app.engine.speed, 1.5);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(_inPlayer(find.byTooltip(AppStrings.addBookmark)));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.bookmarkAdded), findsOneWidget);
    await _letMessageGo(tester);
    expect(find.text(AppStrings.bookmarkAdded), findsNothing, reason: 'the message goes away by itself');
    // The button is now "on": tapping it again at the same moment removes that bookmark.
    await tester.tap(_inPlayer(find.byTooltip(AppStrings.removeBookmark)));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.bookmarkRemoved), findsOneWidget);
    expect(
      await app.container.read(appDatabaseProvider).bookmarkPlaces('content://media/external/audio/media/2'),
      isEmpty,
    );
    expect(_inPlayer(find.byTooltip(AppStrings.addBookmark)), findsOneWidget);
    await _letMessageGo(tester);

    // Closed from the notification while the screen is open → the screen goes away.
    await app.player.stop();
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsNothing);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.descendant(of: find.byType(MiniPlayer), matching: find.text('Beta')), findsNothing);
  });

  testWidgets('song ⋮ → Add to playlist → new playlist; play it from the Playlists tab', (tester) async {
    final app = await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);

    await tester.longPress(find.text('Gamma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.addToPlaylist));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.newPlaylist));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Evening');
    await tester.tap(find.text(AppStrings.create));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.addedToPlaylist('Evening')), findsOneWidget);

    await tester.tap(find.text(AppStrings.tabPlaylists));
    await tester.pumpAndSettle();
    expect(find.text('Evening'), findsOneWidget);
    await tester.tap(find.text('Evening'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.playAll));
    await tester.pumpAndSettle();
    expect(app.engine.loaded?.title, 'Gamma');
  });

  testWidgets('song ⋮ → Play next puts it after the current song', (tester) async {
    final app = await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Gamma').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.playNext));
    await tester.pumpAndSettle();
    expect(app.engine.prepared?.title, 'Gamma');
    expect(find.text(AppStrings.willPlayNext), findsOneWidget);
  });

  testWidgets('Home shows Continue listening for a long file and resumes it', (tester) async {
    final app = await _pump(tester);
    await app.db.saveResumePoint(
      song('Long talk', length: const Duration(hours: 1)),
      const Duration(minutes: 20),
      const Duration(hours: 1),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.continueListening), findsOneWidget);
    expect(find.text(AppStrings.timeLeft('40:00')), findsOneWidget);
    await tester.tap(find.text('Long talk'));
    await tester.pumpAndSettle();
    expect(app.engine.loaded?.title, 'Long talk');
    expect(app.engine.loadedStart, const Duration(minutes: 19, seconds: 57));
  });

  testWidgets('a broken file shows one kind message', (tester) async {
    final app = await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    app.engine.emitError('file: cannot open');
    await tester.pump(const Duration(seconds: 4)); // told only when it doesn't play on (round 3)
    await tester.pump();
    expect(find.text(AppStrings.playFailed), findsOneWidget);
  });

  testWidgets('Settings → Keep playing when screen is off opens the help page', (tester) async {
    await _pump(tester);
    await tester.tap(find.byTooltip(AppStrings.moreOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.settings));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text(AppStrings.keepPlayingTitle), 100);
    await tester.tap(find.text(AppStrings.keepPlayingTitle));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.keepPlayingSamsung), findsOneWidget);
  });

  testWidgets('Now playing fits a small phone (320 x 640) with big text; play button on screen', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final app = await _pump(tester);
    await app.player.playItems([song('A rather long title of a Sunday teaching that wraps onto two lines')], 0);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final play = tester.getRect(_inPlayer(find.byTooltip(AppStrings.pause)));
    expect(play.bottom, lessThanOrEqualTo(640), reason: 'the main button is visible without scrolling');
  });

  testWidgets('round 5: back 10 / forward 30 sit next to Play and work; the tool bar has the other tools', (
    tester,
  ) async {
    final app = await _pump(tester);
    await app.player.playItems([song('Long talk', length: const Duration(hours: 2))], 0);
    await tester.pumpAndSettle();
    app.engine.emitDuration(const Duration(hours: 2));
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();

    final play = tester.getCenter(_inPlayer(find.byTooltip(AppStrings.pause)));
    final back = tester.getCenter(_inPlayer(find.byTooltip(AppStrings.back10)));
    final forward = tester.getCenter(_inPlayer(find.byTooltip(AppStrings.forward30)));
    expect((back.dy - play.dy).abs(), lessThan(4), reason: 'same row as Play');
    expect((forward.dy - play.dy).abs(), lessThan(4));
    expect(back.dx, lessThan(play.dx));
    expect(forward.dx, greaterThan(play.dx));

    await app.player.seek(const Duration(minutes: 10));
    await tester.tap(_inPlayer(find.byTooltip(AppStrings.back10)));
    await tester.pump();
    expect(app.engine.calls.last, 'seek:${const Duration(minutes: 9, seconds: 50).inSeconds}');
    await tester.tap(_inPlayer(find.byTooltip(AppStrings.forward30)));
    await tester.pump();
    expect(app.engine.calls.last, 'seek:${const Duration(minutes: 10, seconds: 20).inSeconds}');

    for (final word in ['×1', 'A-B', AppStrings.toolMark, AppStrings.toolShuffle, AppStrings.toolRepeat]) {
      expect(_inPlayer(find.text(word)), findsOneWidget, reason: word);
    }
    expect(_inPlayer(find.text(AppStrings.backToVideo)), findsNothing, reason: 'only for a video');
  });

  testWidgets('round 5: a video played as audio shows "Back to video" on its own line', (tester) async {
    final app = await _pump(tester);
    await app.player.playItems([
      const QueueItem(uri: 'content://media/video/9', title: 'Service', durationMs: 3600000, isVideo: true),
    ], 0);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MiniPlayer));
    await tester.pumpAndSettle();
    final pill = _inPlayer(find.text(AppStrings.backToVideo));
    expect(pill, findsOneWidget);
    expect(tester.getCenter(pill).dy, lessThan(tester.getCenter(_inPlayer(find.byTooltip(AppStrings.pause))).dy));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('small phone, big text', const Size(320, 640), 1.3),
    ('normal phone', const Size(392, 850), 1.0),
    ('phone sideways', const Size(850, 392), 1.0),
    ('tablet', const Size(800, 1280), 1.0),
  ]) {
    testWidgets('round 5: Now playing (video as audio) fits: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final app = await _pump(tester);
      await app.player.playItems([
        const QueueItem(
          uri: 'content://media/video/9',
          title: 'CAPACITY AND STATURE (THE MYSTERY OF STATURE AND DOMINION) WITH APOSTLE',
          durationMs: 18000000,
          isVideo: true,
        ),
      ], 0);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(MiniPlayer));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final tip in [AppStrings.back10, AppStrings.pause, AppStrings.forward30, AppStrings.speed]) {
        await tester.ensureVisible(_inPlayer(find.byTooltip(tip)));
        expect(_inPlayer(find.byTooltip(tip)), findsOneWidget, reason: '$name: $tip');
      }
      expect(tester.takeException(), isNull);
    });
  }
}

/// Short messages: the show animation, then about 2 s on screen, then the hide animation.
Future<void> _letMessageGo(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}
