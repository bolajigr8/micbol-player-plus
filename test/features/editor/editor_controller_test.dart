import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';
import 'package:micbol_player/features/editor/providers/editor_controller.dart';
import 'package:micbol_player/features/editor/providers/save_controller.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_editor.dart';
import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

class _Setup {
  _Setup(this.container, this.waves, this.player, this.maker, this.db, this.music, this.work);

  final ProviderContainer container;
  final FakeWaveformSource waves;
  final FakeEditorPlayer player;
  final FakeClipMaker maker;
  final AppDatabase db;
  final FakeEngine music;
  final FakeSaveWork work;

  EditorController get editor => container.read(editorProvider.notifier);
  EditorView get view => container.read(editorProvider);
  SaveController get saver => container.read(saveProvider.notifier);
  SaveView get save => container.read(saveProvider);
}

const _talk = 'content://media/talk';
const _song = 'content://media/song';

Future<_Setup> _setup({
  Map<String, Duration> lengths = const {_talk: Duration(minutes: 10), _song: Duration(seconds: 30)},
  Map<String, String> failing = const {},
  bool holdWaves = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final waves = FakeWaveformSource(lengths: lengths, failing: failing, hold: holdWaves);
  final player = FakeEditorPlayer();
  final maker = FakeClipMaker();
  final music = FakeEngine();
  final work = FakeSaveWork();
  final db = testDatabase();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      appDatabaseProvider.overrideWithValue(db),
      ...playerOverrides(engine: music),
      ...editorOverrides(waves: waves, player: player, maker: maker, work: work),
    ],
  );
  // Keep the (auto-closing) editor and save screen alive like an open screen does.
  container
    ..listen(editorProvider, (_, _) {})
    ..listen(saveProvider, (_, _) {});
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  return _Setup(container, waves, player, maker, db, music, work);
}

const _open = EditorRequest(uri: _talk, title: 'Sunday talk');
Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  test('saving pauses drawing the picture and goes on with it afterwards (round 4: save stuck at 0 %)', () async {
    final t = await _setup(holdWaves: true);
    unawaited(t.editor.open(_open));
    await pumpEventQueue();
    expect(t.view.stage, EditorStage.ready);
    expect(t.view.drawing, isTrue);
    expect(t.waves.asked, [_talk]);

    t.saver.save(name: 'x', quality: ExportQuality.small, whatsappStatus: false);
    expect(t.waves.cancelled, 1); // the reading stops while saving
    t.maker.events.add(
      const MakeDone(uri: 'content://saved/1', inMusic: true, duration: Duration(minutes: 10), sizeBytes: 1),
    );
    await pumpEventQueue();
    expect(t.save.phase, SavePhase.done);
    expect(t.waves.asked, [_talk, _talk]); // drawn again after the save
    t.waves.release();
    await pumpEventQueue();
    expect(t.view.drawing, isFalse);
  });

  test('opens a file: whole file selected, waveform read, the music paused', () async {
    final t = await _setup();
    t.container.read(playerControllerProvider); // the music player is listening to its engine
    await t.container.read(playerControllerProvider.notifier).playItems([song('x')], 0);
    t.music.emitPlaying(true);
    await pumpEventQueue();
    expect(t.container.read(playerControllerProvider).playing, isTrue);
    await t.editor.open(_open);
    expect(t.view.stage, EditorStage.ready);
    expect(t.view.length, s(600));
    expect((t.view.selStart, t.view.selEnd), (Duration.zero, s(600)));
    expect((t.view.winStart, t.view.winLength), (Duration.zero, s(600)));
    expect(t.view.peaks.single, isNotNull);
    await pumpEventQueue();
    expect(t.music.isPlaying, isFalse);
  });

  test('a first selection (A–B, bookmark) is used and shown with room around it', () async {
    final t = await _setup();
    await t.editor.open(
      const EditorRequest(
        uri: _talk,
        title: 'x',
        selectStart: Duration(seconds: 100),
        selectEnd: Duration(seconds: 200),
      ),
    );
    expect((t.view.selStart, t.view.selEnd), (s(100), s(200)));
    expect(t.view.winStart, s(85));
    expect(t.view.winLength, s(130));
    // A bookmark gives only a start: from there to the end.
    await t.editor.open(const EditorRequest(uri: _talk, title: 'x', selectStart: Duration(seconds: 590)));
    expect((t.view.selStart, t.view.selEnd), (s(590), s(600)));
  });

  test("a file that can't be read shows a kind message", () async {
    final t = await _setup(failing: {_talk: 'no_audio'});
    await t.editor.open(_open);
    expect(t.view.stage, EditorStage.failed);
    expect(t.view.failure, AppStrings.editorNoSound);
    final u = await _setup(failing: {_talk: 'decode_failed'});
    await u.editor.open(_open);
    expect(u.view.failure, AppStrings.editorCantOpen);
  });

  test('marks: typed times (also with a comma), nudges, start must stay before end', () async {
    final t = await _setup();
    await t.editor.open(_open);
    expect(t.editor.typed(Marker.start, '2:27'), isTrue);
    expect(t.view.selStart, s(147));
    expect(t.view.message, AppStrings.jumpedTo('2:27.0'));
    expect(t.editor.typed(Marker.end, '4:02,5'), isTrue);
    expect(t.view.selEnd, s(242.5));
    expect(t.editor.typed(Marker.end, 'abc'), isFalse);
    expect(t.view.message, AppStrings.typeTimeHint);
    expect(t.editor.typed(Marker.end, '11:00'), isFalse); // longer than the file
    expect(t.editor.typed(Marker.start, '5:00'), isFalse); // after the end
    expect(t.view.message, AppStrings.startBeforeEnd('4:02.5'));
    expect(t.view.selStart, s(147));

    t.editor.setActive(Marker.start);
    t.editor
      ..nudge(s(1))
      ..nudge(s(-0.1));
    expect(t.view.selStart, s(147.9));
    t.editor.setActive(Marker.end);
    t.editor.nudge(s(-0.1));
    expect(t.view.selEnd, s(242.4));
    expect(t.view.playhead, s(242.4)); // you hear the new spot
  });

  test('Start here / End here use the playhead; ±10 s stays inside the file', () async {
    final t = await _setup();
    await t.editor.open(_open);
    await t.editor.seekTo(s(30));
    t.editor.markHere(Marker.start);
    await t.editor.skip(s(10));
    t.editor.markHere(Marker.end);
    expect((t.view.selStart, t.view.selEnd), (s(30), s(40)));
    await t.editor.skip(s(-100));
    expect(t.view.playhead, Duration.zero);
    await t.editor.skip(s(9999));
    expect(t.view.playhead, s(600));
  });

  test('keep, cut out, undo and redo', () async {
    final t = await _setup();
    await t.editor.open(_open);
    t.editor
      ..setMarker(Marker.start, s(60))
      ..setMarker(Marker.end, s(180));
    await t.editor.keepPart();
    expect(t.view.length, s(120));
    expect((t.view.selStart, t.view.selEnd), (Duration.zero, s(120)));
    expect(t.view.message, AppStrings.keptPart('2:00.0'));
    expect(t.view.changedSinceSave, isTrue);

    t.editor
      ..setMarker(Marker.start, s(10))
      ..setMarker(Marker.end, s(20));
    await t.editor.cutPart();
    expect(t.view.length, s(110));
    expect(t.view.edit.segments, [Segment(0, s(60), s(70)), Segment(0, s(80), s(180))]);
    expect(t.view.playhead, s(8)); // just before the join

    t.editor.undo();
    expect(t.view.length, s(120));
    t.editor.undo();
    expect(t.view.length, s(600));
    expect(t.view.canUndo, isFalse);
    t.editor.redo();
    expect(t.view.length, s(120));
    expect(t.view.message, AppStrings.redone);
  });

  test('cutting out everything is refused with a kind message', () async {
    final t = await _setup();
    await t.editor.open(_open);
    await t.editor.cutPart();
    expect(t.view.message, AppStrings.nothingWouldBeLeft);
    expect(t.view.length, s(600));
    expect(t.view.canUndo, isFalse);
  });

  test('fade and volume are one undo step', () async {
    final t = await _setup();
    await t.editor.open(_open);
    await t.editor.setSound(fadeIn: s(2), fadeOut: s(3), volume: 1.5);
    expect(t.view.edit.fadeIn, s(2));
    expect(t.view.edit.volume, 1.5);
    t.editor.undo();
    expect(t.view.edit.fadeIn, Duration.zero);
    expect(t.view.edit.volume, 1.0);
  });

  test('join a file adds it at the end and selects it', () async {
    final t = await _setup();
    await t.editor.open(_open);
    await t.editor.join(const EditorRequest(uri: _song, title: 'Song'));
    expect(t.view.length, s(630));
    expect(t.view.edit.sources.length, 2);
    expect(t.view.peaks.length, 2);
    expect((t.view.selStart, t.view.selEnd), (s(600), s(630)));
    expect(t.view.message, AppStrings.joinedFile('Song'));
  });

  test('preview plays the result piece by piece and follows the playhead', () async {
    final t = await _setup();
    await t.editor.open(_open);
    t.editor
      ..setMarker(Marker.start, s(100))
      ..setMarker(Marker.end, s(110));
    await t.editor.cutPart(); // result: 0–100 then 110–600
    await t.editor.seekTo(s(95));
    await t.editor.togglePlay();
    expect(t.view.playing, isTrue);
    expect(t.player.parts.last, (_talk, s(95), s(100)));
    t.player.position.add(s(97));
    expect(t.view.playhead, s(97));
    t.player.ended.add(null);
    await pumpEventQueue();
    expect(t.player.parts.last, (_talk, s(110), s(600)));
    t.player.position.add(s(111));
    expect(t.view.playhead, s(101)); // result time
    t.player.position.add(s(50)); // a late reading from before: ignored
    expect(t.view.playhead, s(101));
    await t.editor.togglePlay();
    expect(t.view.playing, isFalse);
    expect(t.player.calls.last, 'pause');
    await t.editor.togglePlay();
    expect(t.player.calls.last, 'resume');
  });

  test('end of a part: "finished" moves on once; without it, the position at the end does', () async {
    final t = await _setup();
    await t.editor.open(_open);
    t.editor
      ..setMarker(Marker.start, s(100))
      ..setMarker(Marker.end, s(110));
    await t.editor.cutPart(); // result: 0–100 then 110–600
    await t.editor.seekTo(s(99));
    await t.editor.togglePlay();
    t.player.position.add(s(100)); // at the end of the first part…
    t.player.ended.add(null); // …and the player says so
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(t.player.parts.map((p) => p.$2), [s(99), s(110)]); // moved on once only
    expect(t.view.playing, isTrue);

    // The player never says "finished": the position at the end is enough.
    await t.editor.seekTo(s(95));
    t.player.position.add(s(100));
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(t.player.parts.last, (_talk, s(110), s(600)));
  });

  test('"Play this part" plays the selection and comes back to its start', () async {
    final t = await _setup();
    await t.editor.open(_open);
    t.editor
      ..setMarker(Marker.start, s(20))
      ..setMarker(Marker.end, s(25));
    await t.editor.togglePlayPart();
    expect(t.player.parts.last, (_talk, s(20), s(25)));
    expect(t.view.playingPart, isTrue);
    t.player.ended.add(null);
    await pumpEventQueue();
    expect(t.view.playing, isFalse);
    expect(t.view.playhead, s(20));
  });

  test('zoom in / out / all stay inside the file', () async {
    final t = await _setup();
    await t.editor.open(_open);
    t.editor.zoomIn();
    expect(t.view.winLength, s(300));
    for (var i = 0; i < 20; i++) {
      t.editor.zoomIn();
    }
    expect(t.view.winLength, EditorController.minWindow);
    t.editor.showFrom(s(9999));
    expect(t.view.winStart, s(595));
    t.editor.zoomAll();
    expect((t.view.winStart, t.view.winLength), (Duration.zero, s(600)));
  });

  test('closing the editor lets go of its player', () async {
    final t = await _setup();
    final sub = t.container.listen(editorProvider, (_, _) {});
    await t.editor.open(_open);
    await t.editor.togglePlay();
    sub.close();
    t.container.dispose();
    await pumpEventQueue();
    expect(t.player.disposed, isTrue);
  });

  group('save', () {
    test('marks set but nothing kept: "Only the part you marked" saves just that part (phone test 3)', () async {
      final t = await _setup();
      await t.editor.open(_open);
      expect(t.view.hasMarkedPart, isFalse);
      expect(t.editor.typed(Marker.start, '1:00'), isTrue);
      expect(t.editor.typed(Marker.end, '3:00'), isTrue);
      await pumpEventQueue();
      expect(t.view.playhead, s(180)); // the line went to the typed time
      expect(t.view.hasMarkedPart, isTrue);
      expect(t.view.edit.isUnchanged, isTrue); // "Keep this part" was not pressed
      t.saver.save(name: 'x', quality: ExportQuality.original, whatsappStatus: false, onlyMarked: true);
      expect(t.maker.lastParts!.single.start, s(60));
      expect(t.maker.lastParts!.single.end, s(180));
      expect(t.save.expected, s(120));
      t.saver.cancel();
      await pumpEventQueue();
      expect(t.save.phase, SavePhase.form);
      expect(t.work.calls.last, ('stop', 'cancelled'));
      // "Everything": the whole file, as before.
      t.saver.save(name: 'x', quality: ExportQuality.original, whatsappStatus: false);
      expect((t.maker.lastParts!.single.start, t.maker.lastParts!.single.end), (Duration.zero, s(600)));
    });

    test('saves the edit, adds it to My edits, then leaving needs no question', () async {
      final t = await _setup();
      await t.editor.open(_open);
      t.editor
        ..setMarker(Marker.start, s(60))
        ..setMarker(Marker.end, s(180));
      await t.editor.keepPart();
      t.saver.save(name: 'Good part', quality: ExportQuality.small, whatsappStatus: false);
      expect(t.save.phase, SavePhase.saving);
      expect(t.maker.lastName, 'Good part');
      expect(t.maker.lastQuality, ExportQuality.small);
      expect(t.maker.lastParts!.single.start, s(60));
      t.maker.events.add(const MakeProgress(0.5));
      await pumpEventQueue();
      expect(t.save.progress, 0.5);
      t.maker.events.add(
        const MakeDone(uri: 'content://saved/1', inMusic: true, duration: Duration(seconds: 120), sizeBytes: 960000),
      );
      await pumpEventQueue();
      expect(t.save.phase, SavePhase.done);
      expect(t.save.lengthIsOff, isFalse);
      // The "Saving…" notification: started with the save, followed it, stopped when the file was in Music.
      expect(t.work.calls, [('start', 'Good part'), ('progress', '50'), ('stop', 'saved')]);
      expect(t.view.changedSinceSave, isFalse);
      final list = await t.db.watchSavedClips().first;
      expect(list.single.name, 'Good part');
    });

    test('WhatsApp Status keeps the first 90 seconds; an empty name gets a suggested one', () async {
      final t = await _setup();
      await t.editor.open(_open);
      t.saver.save(name: '  ', quality: ExportQuality.normal, whatsappStatus: true);
      expect(t.maker.lastParts!.single.end, s(90));
      expect(t.maker.lastName, 'Sunday talk (part)');
      expect(t.save.expected, s(90));
    });

    test('storage full and cancel', () async {
      final t = await _setup();
      await t.editor.open(_open);
      t.saver.save(name: 'x', quality: ExportQuality.high, whatsappStatus: false);
      t.maker.events.add(const MakeFailed(MakeProblem.storageFull));
      await pumpEventQueue();
      expect(t.save.phase, SavePhase.failed);
      expect(t.save.problem, MakeProblem.storageFull);
      t.saver.backToForm();
      t.saver.save(name: 'x', quality: ExportQuality.high, whatsappStatus: false);
      t.saver.cancel();
      await pumpEventQueue();
      expect(t.maker.cancelled, 1);
      expect(t.save.phase, SavePhase.form);
    });

    test('a result more than a second off is pointed out', () async {
      final t = await _setup();
      await t.editor.open(_open);
      t.saver.save(name: 'x', quality: ExportQuality.small, whatsappStatus: false);
      t.maker.events.add(
        const MakeDone(uri: 'content://saved/2', inMusic: false, duration: Duration(seconds: 590), sizeBytes: 1),
      );
      await pumpEventQueue();
      expect(t.save.lengthIsOff, isTrue);
    });
  });
}
