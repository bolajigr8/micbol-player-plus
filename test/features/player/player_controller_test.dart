import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/player/data/play_queue.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/player/services/audio_focus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

class _Setup {
  _Setup(this.container, this.engine, this.focus, this.db, this.asker);

  final ProviderContainer container;
  final FakeEngine engine;
  final FakeFocus focus;
  final AppDatabase db;
  final FakeNotificationAsker asker;

  PlayerController get player => container.read(playerControllerProvider.notifier);
  PlayerState get state => container.read(playerControllerProvider);
}

Future<_Setup> _setup([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final engine = FakeEngine();
  final focus = FakeFocus();
  final asker = FakeNotificationAsker();
  final db = testDatabase();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      appDatabaseProvider.overrideWithValue(db),
      ...playerOverrides(engine: engine, focus: focus, asker: asker),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  container.read(playerControllerProvider); // start listening to the engine
  return _Setup(container, engine, focus, db, asker);
}

Future<void> _settle() => pumpEventQueue();

void main() {
  final a = song('a');
  final b = song('b');
  final c = song('c');
  final talk = song('talk', length: const Duration(minutes: 50));

  test('plays the tapped song, prepares the next, asks for notifications, takes the sound', () async {
    final s = await _setup();
    await s.player.playItems([a, b, c], 1);
    expect(s.engine.loaded, b);
    expect(s.engine.prepared, c);
    expect(s.state.playing, isTrue);
    expect(s.focus.active, isTrue);
    expect(s.asker.asked, 1);
  });

  test('gapless: the prepared song starting moves the queue on and prepares the one after', () async {
    final s = await _setup();
    await s.player.playItems([a, b, c], 0);
    s.engine.emitAdvanced();
    await _settle();
    expect(s.state.current, b);
    expect(s.engine.prepared, c);
    s.engine.emitAdvanced();
    await _settle();
    expect(s.state.current, c);
    expect(s.engine.prepared, isNull, reason: 'last song, repeat off');
    s.engine.emitEnded();
    await _settle();
    expect(s.state.finished, isTrue);
    await s.player.play();
    expect(s.engine.calls, containsAllInOrder(['seek:0', 'play']), reason: 'play after the end starts over');
  });

  test('next / previous: previous restarts the song after 3 seconds', () async {
    final s = await _setup();
    await s.player.playItems([a, b, c], 1);
    await s.player.next();
    expect(s.engine.loaded, c);
    s.engine.emitPosition(const Duration(seconds: 10));
    await s.player.previous();
    expect(s.engine.loaded, c, reason: 'restarted, not moved');
    expect(s.engine.calls.last, 'seek:0');
    s.engine.emitPosition(const Duration(seconds: 1));
    await s.player.previous();
    expect(s.engine.loaded, b);
    await s.player.next();
    await s.player.next();
    expect(s.engine.loaded, c, reason: 'repeat off: next on the last song does nothing');
  });

  test('repeat and shuffle are applied to the engine and remembered', () async {
    final s = await _setup();
    await s.player.playItems([a, b, c], 2);
    await s.player.cycleRepeat(); // all
    expect(s.engine.prepared, a, reason: 'repeat all: after the last comes the first');
    await s.player.cycleRepeat(); // one
    expect(s.engine.loopOne, isTrue);
    expect(s.engine.prepared, isNull);
    await s.player.toggleShuffle();
    final storage = s.container.read(storageServiceProvider);
    expect(storage.getString(StorageKey.playerRepeat), PlayRepeat.one.name);
    expect(storage.getBool(StorageKey.playerShuffle), isTrue);

    final again = await _setup({
      StorageKey.playerRepeat.key: 'all',
      StorageKey.playerShuffle.key: true,
      StorageKey.playerSpeed.key: 1.5,
    });
    expect(again.state.repeat, PlayRepeat.all);
    expect(again.state.shuffle, isTrue);
    await again.player.playItems([a, b, c], 0);
    expect(again.engine.speed, 1.5, reason: 'remembered speed is used for the next song');
  });

  test('long files: position saved, resumed 3 s earlier, forgotten when finished', () async {
    final s = await _setup();
    await s.player.playItems([talk], 0);
    s.engine.emitDuration(const Duration(minutes: 50));
    s.engine.emitPosition(const Duration(minutes: 20));
    await s.player.pause();
    await _settle();
    final saved = await s.db.resumePositions([talk.uri]);
    expect(saved[talk.uri], const Duration(minutes: 20));

    await s.player.playItems([a, talk], 1);
    expect(s.engine.loadedStart, const Duration(minutes: 19, seconds: 57));

    s.engine.emitEnded();
    await _settle();
    expect(await s.db.resumePositions([talk.uri]), isEmpty);
  });

  test('a short song is never remembered', () async {
    final s = await _setup();
    await s.player.playItems([a], 0);
    s.engine.emitDuration(const Duration(minutes: 4));
    s.engine.emitPosition(const Duration(minutes: 2));
    await s.player.pause();
    await _settle();
    expect(await s.db.resumePositions([a.uri]), isEmpty);
  });

  test('calls pause and resume; unplugged headphones pause and stay paused; short sounds duck', () async {
    final s = await _setup();
    await s.player.playItems([a], 0);
    s.focus.controller.add(FocusEvent.pause);
    await _settle();
    expect(s.state.playing, isFalse);
    s.focus.controller.add(FocusEvent.resume);
    await _settle();
    expect(s.state.playing, isTrue);

    s.focus.controller.add(FocusEvent.duck);
    await _settle();
    expect(s.engine.volume, 30);
    s.focus.controller.add(FocusEvent.unduck);
    await _settle();
    expect(s.engine.volume, 100);

    s.focus.controller.add(FocusEvent.noisy);
    await _settle();
    expect(s.state.playing, isFalse);
    s.focus.controller.add(FocusEvent.resume);
    await _settle();
    expect(s.state.playing, isFalse, reason: 'never restarts loudly after unplugging');
  });

  test('speed and boost', () async {
    final s = await _setup();
    await s.player.playItems([a], 0);
    await s.player.setSpeed(1.25);
    await s.player.setBoost(150);
    expect(s.engine.speed, 1.25);
    expect(s.engine.volume, 150);
    expect(s.container.read(storageServiceProvider).getInt(StorageKey.playerBoost), 150);
  });

  test('+30 / -10 stay inside the song', () async {
    final s = await _setup();
    await s.player.playItems([a], 0);
    s.engine.emitDuration(const Duration(minutes: 4));
    s.engine.emitPosition(const Duration(seconds: 5));
    await s.player.rewind();
    expect(s.engine.calls.last, 'seek:0');
    s.engine.emitPosition(const Duration(minutes: 3, seconds: 50));
    await s.player.forward();
    expect(s.engine.calls.last, 'seek:240');
  });

  test('A-B repeat goes to the engine and is cleared for the next song', () async {
    final s = await _setup();
    await s.player.playItems([a, b], 0);
    s.engine.emitPosition(const Duration(seconds: 10));
    await s.player.tapAb();
    s.engine.emitPosition(const Duration(seconds: 25));
    await s.player.tapAb();
    expect(s.engine.ab, (const Duration(seconds: 10), const Duration(seconds: 25)));
    await s.player.next();
    expect(s.state.ab.isActive, isFalse);
    expect(s.engine.ab, (null, null));
  });

  test('sleep timer: end of song pauses before the next starts', () async {
    final s = await _setup();
    await s.player.playItems([a, b], 0);
    s.engine.emitDuration(const Duration(minutes: 4));
    s.player.setSleepAtEndOfItem();
    s.engine.emitPosition(const Duration(minutes: 3, seconds: 59, milliseconds: 800));
    await _settle();
    expect(s.state.playing, isFalse);
    expect(s.state.sleep, isNull);
  });

  test('queue editing: play next, add, remove the current song', () async {
    final s = await _setup();
    await s.player.playItems([a, b], 0);
    await s.player.playNext([c]);
    expect(s.engine.prepared, c);
    await s.player.addToQueue([talk]);
    expect(s.state.queue!.length, 4);
    await s.player.removeFromQueue(0);
    expect(s.engine.loaded, c, reason: 'the following song plays');
    await s.player.stop();
    expect(s.state.queue, isNull);
    expect(s.focus.active, isFalse);
  });

  test('a playback error is reported once per song, when the song did not play on', () async {
    final s = await _setup();
    await s.player.playItems([a, b], 0);
    s.engine
      ..emitError('ad: bad frame')
      ..emitError('ad: bad frame');
    await _settle();
    expect(s.state.errorCount, 0, reason: 'it may still play on (round 3)');
    await s.player.next(); // left without moving: told now
    await _settle();
    expect(s.state.errorCount, 1);
    s.engine
      ..emitError('vd: hardware decoder refused')
      ..emitPosition(const Duration(seconds: 2)); // it plays on
    await s.player.next();
    await _settle();
    expect(s.state.errorCount, 1, reason: 'a song that played on is fine');
  });

  test('bookmarks are saved at the current moment', () async {
    final s = await _setup();
    await s.player.playItems([talk], 0);
    s.engine.emitPosition(const Duration(minutes: 7));
    final id = await s.player.addBookmark(note: 'good part');
    expect(id, isNotNull);
    final marks = await s.db.watchBookmarks(talk.uri).first;
    expect(marks.single.position, const Duration(minutes: 7));
    expect(marks.single.note, 'good part');
  });
}
