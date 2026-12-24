import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/notes/data/notes_reader.dart';
import 'package:micbol_player/features/notes/data/speech_maker.dart';
import 'package:micbol_player/features/notes/data/voice_pack.dart';
import 'package:micbol_player/features/notes/logic/notes_prompt.dart';
import 'package:micbol_player/features/notes/providers/notes_providers.dart';
import 'package:micbol_player/features/notes/screens/notes_check_screen.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_editor.dart';
import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

class _FakeVoiceFiles implements VoiceFiles {
  _FakeVoiceFiles({this.ready = false});

  bool ready;
  int removed = 0;
  StreamController<VoiceDownloadEvent>? downloading;

  @override
  Future<String> folder() async => '/voices';

  @override
  Future<bool> isReady() async => ready;

  @override
  Stream<VoiceDownloadEvent> download() => (downloading = StreamController<VoiceDownloadEvent>()).stream;

  @override
  void cancel() {
    downloading
      ?..add(const VoiceDownloadFailed('cancelled'))
      ..close();
  }

  @override
  Future<void> remove() async {
    removed++;
    ready = false;
  }
}

class _FakeSpeechMaker implements SpeechMaker {
  final jobs = <SpeechJob>[];
  StreamController<SpeechEvent> events = StreamController<SpeechEvent>();
  int cancelled = 0;

  @override
  SpeechTask make(SpeechJob job) {
    jobs.add(job);
    events = StreamController<SpeechEvent>();
    return SpeechTask(events.stream, () {
      cancelled++;
      if (events.isClosed) return;
      events
        ..add(const SpeechFailed('cancelled'))
        ..close();
    });
  }
}

class _FakeReader implements NotesReader {
  String text = '# Faith\n\nFaith comes by hearing. Read Romans 10:17.';
  String? error;
  final opened = <(String, bool)>[];

  @override
  Future<String> read({required String path, required bool isPdf}) async {
    opened.add((path, isPdf));
    if (error != null) throw NotesReadError(error!);
    return text;
  }
}

class _FakePicker extends FakeMediaPicker {
  PickedNotes? notes = const PickedNotes(
    name: 'Walking_by_faith.pdf',
    path: '/cache/notes/w.pdf',
    mimeType: 'application/pdf',
  );

  @override
  Future<PickedNotes?> pickNotes() async => notes;
}

class _App {
  _App(this.container, this.voice, this.speech, this.reader, this.picker, this.maker, this.share, this.work);

  final ProviderContainer container;
  final _FakeVoiceFiles voice;
  final _FakeSpeechMaker speech;
  final _FakeReader reader;
  final _FakePicker picker;
  final FakeClipMaker maker;
  final FakeShare share;
  final FakeSaveWork work;

  AppDatabase get db => container.read(appDatabaseProvider);
}

Future<_App> _pump(WidgetTester tester, {bool voiceReady = true}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final voice = _FakeVoiceFiles(ready: voiceReady);
  final speech = _FakeSpeechMaker();
  final reader = _FakeReader();
  final picker = _FakePicker();
  final maker = FakeClipMaker();
  final share = FakeShare();
  final work = FakeSaveWork();
  final temp = Directory.systemTemp.createTempSync('notes_test');
  addTearDown(() => temp.deleteSync(recursive: true));
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(),
      ),
      ...playerOverrides(engine: FakeEngine()),
      ...editorOverrides(
        waves: FakeWaveformSource(),
        player: FakeEditorPlayer(),
        maker: maker,
        share: share,
        work: work,
      ),
      filePickerProvider.overrideWithValue(picker),
      voiceFilesProvider.overrideWithValue(voice),
      speechMakerProvider.overrideWithValue(speech),
      notesReaderProvider.overrideWithValue(reader),
      notesWorkFolderProvider.overrideWithValue(() async => temp.path),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, voice, speech, reader, picker, maker, share, work);
}

Future<void> _openNotes(WidgetTester tester) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(AppStrings.tabCut)));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(find.text(AppStrings.notesCardTitle), 200);
  await tester.tap(find.text(AppStrings.notesCardTitle));
  await tester.pumpAndSettle();
}

/// Moves the page's list (not a text box in it) step by step until [target] is built.
Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
  final position = tester.state<ScrollableState>(list).position;
  position.jumpTo(0);
  await tester.pump();
  while (target.evaluate().isEmpty && position.pixels < position.maxScrollExtent) {
    position.jumpTo((position.pixels + 200).clamp(0, position.maxScrollExtent));
    await tester.pump();
  }
}

/// Taps [text], scrolling to it first. [settle] false: the next screen keeps moving (the "Making…" bar).
Future<void> _tapText(WidgetTester tester, String text, {bool settle = true}) async {
  if (find.text(text).evaluate().isEmpty) await _scrollTo(tester, find.text(text));
  final target = find.text(text).last;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// "Choose a PDF or text file" → "Which folder?" → New folder [name] → the notes are read.
Future<void> _choosePdf(WidgetTester tester, {String folder = 'Faith series'}) async {
  await _tapText(tester, AppStrings.notesChoosePdf);
  expect(find.text(AppStrings.notesChooseFolder), findsOneWidget);
  await tester.tap(find.text(AppStrings.notesNewFolder).last);
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, folder);
  await tester.tap(find.text(AppStrings.notesCreate));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('without the voice: asks before using data, shows the download, then the buttons work', (tester) async {
    final app = await _pump(tester, voiceReady: false);
    await _openNotes(tester);
    expect(find.text(AppStrings.voiceGetTitle), findsOneWidget);
    final choose = find.widgetWithText(FilledButton, AppStrings.notesChoosePdf);
    expect(tester.widget<FilledButton>(choose).onPressed, isNull, reason: 'no voice yet');

    await _tapText(tester, AppStrings.voiceGet);
    expect(find.text(AppStrings.voiceOnData), findsOneWidget);
    await _tapText(tester, AppStrings.voiceGetNow);
    app.voice.downloading!.add(VoiceDownloadProgress(VoicePack.totalBytes ~/ 2, VoicePack.totalBytes));
    await tester.pump();
    expect(find.text(AppStrings.voiceGetting), findsOneWidget);
    expect(find.textContaining('MB of'), findsOneWidget);

    app.voice.downloading!.add(const VoiceDownloadDone());
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.voiceGetTitle), findsNothing);
    expect(tester.widget<FilledButton>(choose).onPressed, isNotNull);
  });

  testWidgets('a broken download says what to do and can be tried again', (tester) async {
    final app = await _pump(tester, voiceReady: false);
    await _openNotes(tester);
    await _tapText(tester, AppStrings.voiceGet);
    await _tapText(tester, AppStrings.voiceGetNow);
    app.voice.downloading!.add(const VoiceDownloadFailed('offline'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.voiceOffline), findsOneWidget);
    expect(find.text(AppStrings.voiceGet), findsOneWidget);
  });

  testWidgets('PDF → check the text → make → ready; saved in My notes audio', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'An enemy called average');
    expect(app.reader.opened.single, ('/cache/notes/w.pdf', true));
    expect(find.byType(NotesCheckScreen), findsOneWidget);
    expect(find.text('Walking by faith'), findsOneWidget, reason: 'the file name becomes the name');
    expect(find.text(AppStrings.notesInFolder('An enemy called average')), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d+ words')), findsOneWidget);

    await _tapText(tester, AppStrings.notesMake, settle: false);
    final job = app.speech.jobs.single;
    expect(job.speaker, 16, reason: 'Michael');
    expect(job.speed, 0.9);
    expect(job.folder, '/voices');
    expect(app.work.calls.first, ('startVoice', 'Walking by faith'));

    app.speech.events.add(const SpeechProgress(1, 2));
    await tester.pump();
    expect(find.text(AppStrings.notesMaking), findsOneWidget);
    expect(find.text('46%'), findsOneWidget);

    app.speech.events.add(const SpeechDone(Duration(seconds: 42)));
    await tester.pump();
    await tester.pump();
    expect(find.text(AppStrings.notesSavingAudio), findsOneWidget);
    final part = app.maker.lastParts!.single;
    expect(part.uri, startsWith('file://'));
    expect(part.uri, endsWith('.wav'));
    expect(part.end, const Duration(seconds: 42));
    expect(app.maker.lastQuality, ExportQuality.small);
    expect(app.maker.lastName, '01 Walking by faith', reason: 'numbered in its folder');
    expect(app.maker.lastFolder, 'Notes/An enemy called average');

    app.maker.events.add(
      const MakeDone(uri: 'content://media/notes1', inMusic: true, duration: Duration(seconds: 42), sizeBytes: 300000),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.notesReady), findsOneWidget);
    final saved = await tester.runAsync(() => app.db.watchSavedClips(notes: true).first);
    expect(saved!.single.name, 'Walking by faith');
    expect(saved.single.isNotes, isTrue);
    expect(saved.single.folderNumber, 1);
    expect(app.work.calls.last, ('stop', 'saved'));

    await _tapText(tester, AppStrings.shareToWhatsapp);
    expect(app.share.shared.single, ('content://media/notes1', true));
    await _tapText(tester, AppStrings.done);
    expect(find.text(AppStrings.notesFolders), findsOneWidget);
    expect(find.text('An enemy called average'), findsOneWidget);
    expect(find.text(AppStrings.notesFolderInfo(1, '0:42')), findsOneWidget);

    await _tapText(tester, 'An enemy called average');
    expect(find.text(AppStrings.notesPlayAll), findsOneWidget);
    expect(find.text('Walking by faith'), findsOneWidget, reason: 'listed in its folder');
    expect(find.text('1'), findsOneWidget, reason: 'its number');
  });

  testWidgets('cancel while making goes back to the text', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester);
    await _tapText(tester, AppStrings.notesMake, settle: false);
    app.speech.events.add(const SpeechProgress(1, 4));
    await tester.pump();
    await _tapText(tester, AppStrings.cancel, settle: false);
    await tester.pumpAndSettle();
    expect(app.speech.cancelled, 1);
    expect(find.text(AppStrings.notesCheckHint), findsOneWidget, reason: 'back to the text');
    expect(app.work.calls.last, ('stop', 'cancelled'));
  });

  testWidgets('the marks chips put marks in the text; an empty text cannot be made', (tester) async {
    final app = await _pump(tester);
    app.reader.text = '';
    await _openNotes(tester);
    await _choosePdf(tester);
    final make = find.widgetWithText(FilledButton, AppStrings.notesMake);
    await tester.scrollUntilVisible(make, 200, scrollable: find.byType(Scrollable).last);
    expect(tester.widget<FilledButton>(make).onPressed, isNull);

    final field = find.byWidgetPredicate((w) => w is TextField && w.minLines == 8);
    await tester.enterText(field, 'Be still');
    await tester.pumpAndSettle();
    await _tapText(tester, AppStrings.notesAddPause);
    expect(tester.widget<TextField>(field).controller!.text, 'Be still [pause] ');
    expect(tester.widget<FilledButton>(make).onPressed, isNotNull);
  });

  testWidgets('a PDF of photos says how to fix it', (tester) async {
    final app = await _pump(tester);
    app.reader.error = 'no_text';
    await _openNotes(tester);
    await _choosePdf(tester);
    expect(find.text(AppStrings.notesNoText), findsOneWidget);
    expect(find.byType(NotesCheckScreen), findsNothing);
  });

  testWidgets('the guide copies the prompt and sends it to another app', (tester) async {
    final app = await _pump(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _openNotes(tester);
    await _tapText(tester, AppStrings.notesHowTo);
    expect(find.text(AppStrings.guideTitle), findsOneWidget);
    await _tapText(tester, AppStrings.guideCopy);
    expect(copied, notesAiPrompt);
    expect(find.text(AppStrings.guideCopied), findsOneWidget);
    await _tapText(tester, AppStrings.guideSend);
    expect(app.share.texts.single, notesAiPrompt);
  });

  testWidgets('the voice and speed choice is remembered', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester);
    await _tapText(tester, '1.1x');
    final dropdown = find.byType(DropdownButtonFormField<NotesVoice>);
    await tester.scrollUntilVisible(dropdown, -200, scrollable: find.byType(Scrollable).last);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('George').last);
    await tester.pumpAndSettle();
    await _tapText(tester, AppStrings.notesMake, settle: false);
    expect(app.speech.jobs.single.speaker, 26);
    expect(app.speech.jobs.single.speed, 1.1);
    final storage = app.container.read(storageServiceProvider);
    expect(storage.getString(StorageKey.notesVoice), 'bm_george');
    expect(storage.getDouble(StorageKey.notesSpeed), 1.1);
  });

  testWidgets('long notes are made as parts in the folder, one after another, numbered on', (tester) async {
    final app = await _pump(tester);
    final paragraph = List.filled(100, 'word').join(' ');
    app.reader.text = [
      for (var i = 1; i <= 12; i++) ...['# Point $i', '$paragraph.', ''],
    ].join('\n');
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'Long talk');
    final split = find.textContaining('parts of about 5 minutes');
    await _scrollTo(tester, split);
    expect(split, findsOneWidget);

    await _tapText(tester, AppStrings.notesMake, settle: false);
    var made = 0;
    while (find.text(AppStrings.notesReady).evaluate().isEmpty) {
      expect(app.speech.jobs, hasLength(made + 1));
      app.speech.events.add(const SpeechDone(Duration(minutes: 5)));
      await tester.pump();
      await tester.pump();
      expect(app.maker.lastName, '0${made + 1} Walking by faith (Part ${made + 1})');
      expect(app.maker.lastFolder, 'Notes/Long talk');
      app.maker.events.add(
        MakeDone(uri: 'content://notes/$made', inMusic: true, duration: const Duration(minutes: 5), sizeBytes: 1),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      made++;
      expect(made, lessThan(6));
    }
    expect(made, greaterThan(1));
    final saved = await tester.runAsync(() => app.db.watchSavedClips(notes: true).first);
    expect(saved!.map((c) => c.folderNumber).toSet(), {for (var n = 1; n <= made; n++) n});
    expect(find.textContaining('$made parts'), findsOneWidget);
  });

  /// Long notes (2 parts or more) in folder "Long talk", up to the start of making.
  Future<_App> startLong(WidgetTester tester) async {
    final app = await _pump(tester);
    final paragraph = List.filled(100, 'word').join(' ');
    app.reader.text = [
      for (var i = 1; i <= 12; i++) ...['# Point $i', '$paragraph.', ''],
    ].join('\n');
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'Long talk');
    await _tapText(tester, AppStrings.notesMake, settle: false);
    return app;
  }

  Future<void> finishPart(WidgetTester tester, _App app, int n) async {
    app.speech.events.add(const SpeechDone(Duration(minutes: 5)));
    await tester.pump();
    await tester.pump();
    app.maker.events.add(
      MakeDone(uri: 'content://notes/$n', inMusic: true, duration: const Duration(minutes: 5), sizeBytes: 1),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('parts: the screen and the notification say which part is being made', (tester) async {
    final app = await startLong(tester);
    expect(find.text(AppStrings.notesMakingPart(1, 2)), findsOneWidget);
    app.speech.events.add(const SpeechProgress(1, 2));
    await tester.pump();
    expect(app.work.titles.last, AppStrings.notesPartOf('Walking by faith', 1, 2));
    await finishPart(tester, app, 1);
    expect(find.text(AppStrings.notesMakingPart(2, 2)), findsOneWidget);
    app.speech.events.add(const SpeechProgress(1, 2));
    await tester.pump();
    expect(app.work.titles.last, AppStrings.notesPartOf('Walking by faith', 2, 2));
    await tester.pump();
    expect(find.text('73%'), findsOneWidget, reason: 'part 2 half spoken = (1 + 0.46) / 2');
  });

  testWidgets('parts: a problem in part 2 keeps part 1 in the folder and says what happened', (tester) async {
    final app = await startLong(tester);
    await finishPart(tester, app, 1);
    app.speech.events.add(const SpeechFailed('failed'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.notesFailed), findsOneWidget);
    final saved = await tester.runAsync(() => app.db.watchSavedClips(notes: true).first);
    expect(saved!.map((c) => c.name), ['Walking by faith (Part 1)']);
    expect(saved.single.folderNumber, 1);
    expect(app.work.calls.last.$1, 'stop');
  });

  testWidgets('parts: cancel in part 2 goes back to the text; part 1 stays, nothing more is made', (tester) async {
    final app = await startLong(tester);
    await finishPart(tester, app, 1);
    await _tapText(tester, AppStrings.cancel, settle: false);
    await tester.pumpAndSettle();
    expect(app.speech.cancelled, 1);
    expect(app.speech.jobs, hasLength(2), reason: 'no part 3 started');
    expect(find.text(AppStrings.notesCheckHint), findsOneWidget);
    expect(app.work.calls.last, ('stop', 'cancelled'));
    final saved = await tester.runAsync(() => app.db.watchSavedClips(notes: true).first);
    expect(saved, hasLength(1));
  });

  testWidgets('parts: a full phone while saving part 1 says so', (tester) async {
    final app = await startLong(tester);
    app.speech.events.add(const SpeechDone(Duration(minutes: 5)));
    await tester.pump();
    await tester.pump();
    app.maker.events.add(const MakeFailed(MakeProblem.storageFull));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.voiceStorageFull), findsOneWidget);
    expect(app.speech.jobs, hasLength(1));
  });

  testWidgets('a second audio in the same folder gets the next number; another folder starts at 1', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    Future<void> makeOne(String folder, {bool fresh = true}) async {
      if (fresh) {
        await _choosePdf(tester, folder: folder);
      } else {
        await _tapText(tester, AppStrings.notesChoosePdf);
        await tester.tap(find.text(folder).last);
        await tester.pumpAndSettle();
      }
      await _tapText(tester, AppStrings.notesMake, settle: false);
      app.speech.events.add(const SpeechDone(Duration(seconds: 30)));
      await tester.pump();
      await tester.pump();
      app.maker.events.add(
        const MakeDone(uri: 'content://n', inMusic: true, duration: Duration(seconds: 30), sizeBytes: 1),
      );
      await tester.pumpAndSettle();
      await _tapText(tester, AppStrings.done);
    }

    await makeOne('Series A');
    expect(app.maker.lastName, '01 Walking by faith');
    await makeOne('Series A', fresh: false);
    expect(app.maker.lastName, '02 Walking by faith');
    expect(app.maker.lastFolder, 'Notes/Series A');
    await makeOne('Series B');
    expect(app.maker.lastName, '01 Walking by faith');
    expect(find.text(AppStrings.notesFolderInfo(2, '1:00')), findsOneWidget);
  });

  testWidgets('a folder name with odd characters makes a safe folder in Music', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'Faith/Works: "part" one?');
    await _tapText(tester, AppStrings.notesMake, settle: false);
    app.speech.events.add(const SpeechDone(Duration(seconds: 30)));
    await tester.pump();
    await tester.pump();
    expect(app.maker.lastFolder, 'Notes/Faith Works part one');
  });

  testWidgets('the folder page: play all in order, rename, remove keeps the audio', (tester) async {
    final app = await _pump(tester);
    final id = await tester.runAsync(() async {
      final id = await app.db.addNotesFolder('Average');
      for (var n = 1; n <= 3; n++) {
        await app.db.addSavedClip(
          uri: 'content://a/$n',
          name: 'Talk $n',
          duration: const Duration(minutes: 1),
          sizeBytes: 1,
          inMusic: true,
          isNotes: true,
          folderId: id,
          folderNumber: n,
        );
      }
      return id;
    });
    await _openNotes(tester);
    await _tapText(tester, 'Average');
    expect(find.text('Talk 1'), findsOneWidget);
    expect(find.text('Talk 3'), findsOneWidget);
    await _tapText(tester, AppStrings.notesPlayAll);
    final queue = app.container.read(playerControllerProvider).queue;
    expect(queue!.entries.map((e) => e.item.title), ['Talk 1', 'Talk 2', 'Talk 3']);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip(AppStrings.moreOptions).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.notesRenameFolder));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Not average');
    await tester.tap(find.text(AppStrings.notesCreate));
    await tester.pumpAndSettle();
    expect(find.text('Not average'), findsOneWidget, reason: 'the title follows the new name');

    await tester.tap(find.byTooltip(AppStrings.moreOptions).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.notesRemoveFolder));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.remove));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.notesOtherAudio), findsOneWidget, reason: 'back on Notes; audio now without a folder');
    final folders = await tester.runAsync(() => app.db.watchNotesFolders().first);
    expect(folders!.where((f) => f.id == id), isEmpty);
    final clips = await tester.runAsync(() => app.db.watchSavedClips(notes: true).first);
    expect(clips, hasLength(3));
  });

  testWidgets('new notes while an audio is being made: says to wait and shows the one being made', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'First');
    await _tapText(tester, AppStrings.notesMake, settle: false);
    app.speech.events.add(const SpeechProgress(1, 4));
    await tester.pump();
    await tester.pageBack(); // back to Notes while it goes on
    await tester.pump(const Duration(milliseconds: 500));
    await _tapText(tester, AppStrings.notesPasteText, settle: false);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('First').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(AppStrings.notesWaitForIt), findsOneWidget);
    expect(find.text(AppStrings.notesMaking), findsOneWidget, reason: 'the audio being made is shown');
    expect(app.speech.jobs, hasLength(1));
  });

  testWidgets('a folder removed while its audio is made: the audio is kept without a folder', (tester) async {
    final app = await _pump(tester);
    await _openNotes(tester);
    await _choosePdf(tester, folder: 'Short lived');
    await _tapText(tester, AppStrings.notesMake, settle: false);
    final folders = await tester.runAsync(() => app.db.watchNotesFolders().first);
    await tester.runAsync(() => app.db.removeNotesFolder(folders!.single.id));
    app.speech.events.add(const SpeechDone(Duration(seconds: 30)));
    await tester.pump();
    await tester.pump();
    app.maker.events.add(
      const MakeDone(uri: 'content://n', inMusic: true, duration: Duration(seconds: 30), sizeBytes: 1),
    );
    await tester.pumpAndSettle();
    final loose = await tester.runAsync(() => app.db.watchSavedClips(notes: true, looseOnly: true).first);
    expect(loose!.single.name, 'Walking by faith');
    await _tapText(tester, AppStrings.done);
    expect(find.text(AppStrings.notesOtherAudio), findsOneWidget);
  });
}
