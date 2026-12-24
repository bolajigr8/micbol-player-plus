import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/services/storage_service.dart';
import '../../editor/data/editor_services.dart';
import '../../editor/logic/edit_list.dart';
import '../data/notes_reader.dart';
import '../data/speech_maker.dart';
import '../data/voice_pack.dart';
import '../logic/notes_script.dart';

// ---- Services (replaced in tests) ------------------------------------------------------------------------------

final voiceFilesProvider = Provider<VoiceFiles>(
  (_) => VoiceFilesOnPhone(() async => (await getApplicationSupportDirectory()).path),
);
final speechMakerProvider = Provider<SpeechMaker>((_) => SherpaSpeechMaker());
final notesReaderProvider = Provider<NotesReader>((_) => NotesReaderOnPhone());

/// Where the WAV is made before it becomes an M4A (the app's cache).
final notesWorkFolderProvider = Provider<Future<String> Function()>(
  (_) =>
      () async => p.join((await getTemporaryDirectory()).path, 'notes_audio'),
);

/// Audio made by Notes to audio, newest first.
/// Notes audio that is in no folder (made before folders came, or its folder was removed).
final notesClipsProvider = StreamProvider<List<SavedClip>>(
  (ref) => ref.watch(appDatabaseProvider).watchSavedClips(notes: true, looseOnly: true),
);

/// The notes folders, newest first (phone test round 4).
final notesFoldersProvider = StreamProvider<List<NotesFolder>>(
  (ref) => ref.watch(appDatabaseProvider).watchNotesFolders(),
);

/// One folder's audios, in order.
final folderClipsProvider = StreamProvider.family<List<SavedClip>, int>(
  (ref, folderId) => ref.watch(appDatabaseProvider).watchFolderClips(folderId),
);

// ---- The voice (download once) ---------------------------------------------------------------------------------

enum VoiceStatus { checking, missing, downloading, ready }

class VoiceSetupState {
  const VoiceSetupState({this.status = VoiceStatus.checking, this.received = 0, this.problem});

  final VoiceStatus status;
  final int received;

  /// The last download's problem: "offline", "storage_full", "server", "failed" (null = none).
  final String? problem;

  int get total => VoicePack.totalBytes;
  double get fraction => total == 0 ? 0 : (received / total).clamp(0, 1);
}

class VoiceSetup extends Notifier<VoiceSetupState> {
  StreamSubscription<VoiceDownloadEvent>? _sub;

  @override
  VoiceSetupState build() {
    ref.onDispose(() => unawaited(_sub?.cancel()));
    unawaited(_check());
    return const VoiceSetupState();
  }

  Future<void> _check() async {
    var ready = false;
    try {
      ready = await ref.read(voiceFilesProvider).isReady();
    } on Object {
      // Can't look at the files (storage problem): offer "Get the voice" instead of waiting forever.
    }
    if (!ref.mounted || state.status == VoiceStatus.downloading) return;
    state = VoiceSetupState(status: ready ? VoiceStatus.ready : VoiceStatus.missing);
  }

  void download() {
    if (state.status == VoiceStatus.downloading || state.status == VoiceStatus.ready) return;
    state = VoiceSetupState(status: VoiceStatus.downloading, received: state.received);
    // A notification keeps the download going when the app is minimised (phone test round 4).
    final work = ref.read(saveWorkProvider);
    unawaited(work.start(AppStrings.voiceDownloadTitle, download: true));
    var shown = -1;
    _sub = ref.read(voiceFilesProvider).download().listen((event) {
      if (!ref.mounted) return;
      switch (event) {
        case VoiceDownloadProgress(:final received):
          state = VoiceSetupState(status: VoiceStatus.downloading, received: received);
          final percent = (state.fraction * 100).floor();
          if (percent != shown) {
            shown = percent;
            unawaited(work.progress(AppStrings.voiceDownloadTitle, percent));
          }
        case VoiceDownloadDone():
          unawaited(work.stop(AppStrings.voiceDownloadTitle, NotesMaker._away ? 'saved' : 'quiet'));
          state = const VoiceSetupState(status: VoiceStatus.ready, received: 0);
        case VoiceDownloadFailed(:final code):
          unawaited(
            work.stop(AppStrings.voiceDownloadTitle, code == 'cancelled' || !NotesMaker._away ? 'cancelled' : 'failed'),
          );
          state = VoiceSetupState(
            status: VoiceStatus.missing,
            received: state.received,
            problem: code == 'cancelled' ? null : code,
          );
      }
    });
  }

  void cancel() => ref.read(voiceFilesProvider).cancel();

  Future<void> remove() async {
    await ref.read(voiceFilesProvider).remove();
    if (ref.mounted) state = const VoiceSetupState(status: VoiceStatus.missing);
  }
}

final voiceSetupProvider = NotifierProvider<VoiceSetup, VoiceSetupState>(VoiceSetup.new);

// ---- Voice and speed choice (remembered) -----------------------------------------------------------------------

class NotesVoiceChoice extends Notifier<NotesVoice> {
  @override
  NotesVoice build() => voiceById(ref.read(storageServiceProvider).getString(StorageKey.notesVoice));

  void choose(NotesVoice voice) {
    state = voice;
    unawaited(ref.read(storageServiceProvider).setString(StorageKey.notesVoice, voice.id));
  }
}

final notesVoiceProvider = NotifierProvider<NotesVoiceChoice, NotesVoice>(NotesVoiceChoice.new);

/// 0.7–1.2; 0.9 like the Elder videos.
class NotesSpeed extends Notifier<double> {
  static const values = [0.7, 0.8, 0.9, 1.0, 1.1, 1.2];

  @override
  double build() {
    final saved = ref.read(storageServiceProvider).getDouble(StorageKey.notesSpeed);
    return values.contains(saved) ? saved! : 0.9;
  }

  void set(double speed) {
    if (!values.contains(speed)) return;
    state = speed;
    unawaited(ref.read(storageServiceProvider).setDouble(StorageKey.notesSpeed, speed));
  }
}

final notesSpeedProvider = NotifierProvider<NotesSpeed, double>(NotesSpeed.new);

// ---- Making the audio ------------------------------------------------------------------------------------------

enum NotesPhase { idle, making, saving, done, failed }

class NotesMakeState {
  const NotesMakeState({
    this.phase = NotesPhase.idle,
    this.title = '',
    this.folderName = '',
    this.part = 1,
    this.parts = 1,
    this.done = 0,
    this.total = 0,
    this.saveFraction = 0,
    this.startedAt,
    this.results = const [],
    this.problem,
  });

  final NotesPhase phase;
  final String title;
  final String folderName;

  /// Long notes are made as parts (phone test round 4): this is part [part] of [parts].
  final int part;
  final int parts;

  /// Sentences of this part spoken so far, of [total].
  final int done;
  final int total;
  final double saveFraction;
  final DateTime? startedAt;

  /// The audios made, in order (one per part).
  final List<MakeDone> results;

  /// "no_voice", "nothing_to_say", "storage_full" or "failed".
  final String? problem;

  bool get busy => phase == NotesPhase.making || phase == NotesPhase.saving;

  MakeDone? get result => results.isEmpty ? null : results.first;

  Duration get resultLength => results.fold(Duration.zero, (sum, r) => sum + r.duration);

  /// 0..1 overall. In each part the voice is 92 %, turning it into a small M4A in Music the rest.
  double get fraction {
    final inPart = switch (phase) {
      NotesPhase.making => total == 0 ? 0.0 : done / total * 0.92,
      NotesPhase.saving => 0.92 + saveFraction * 0.08,
      NotesPhase.done => 1.0,
      _ => 0.0,
    };
    if (phase == NotesPhase.done) return 1;
    if (!busy) return 0;
    return ((part - 1) + inPart) / parts;
  }

  /// About how long the rest takes (null until it can be guessed).
  Duration? timeLeft(DateTime now) {
    final started = startedAt;
    final f = fraction;
    if (started == null || f < 0.03 || f >= 1) return null;
    return now.difference(started) * ((1 - f) / f);
  }

  NotesMakeState copyWith({NotesPhase? phase, int? part, int? done, int? total, double? saveFraction}) =>
      NotesMakeState(
        phase: phase ?? this.phase,
        title: title,
        folderName: folderName,
        part: part ?? this.part,
        parts: parts,
        done: done ?? this.done,
        total: total ?? this.total,
        saveFraction: saveFraction ?? this.saveFraction,
        startedAt: startedAt,
        results: results,
      );
}

/// Why making stopped ("cancelled", "failed", a speech or save problem code).
class _Stop implements Exception {
  const _Stop(this.code);

  final String code;
}

class NotesMaker extends Notifier<NotesMakeState> {
  SpeechTask? _speech;
  MakeTask? _save;
  String _wav = '';
  int _shownPercent = -1;
  bool _cancelled = false;

  @override
  NotesMakeState build() {
    final work = ref.read(saveWorkProvider);
    ref.onDispose(() {
      _speech?.cancel();
      _save?.cancel();
      if (_speech != null || _save != null) unawaited(work.stop('', 'cancelled'));
    });
    return const NotesMakeState();
  }

  /// Makes [text] into audio in the notes folder [folderId] ([folderName]): one file, or Part 1, Part 2 … when it is
  /// long. Files go to Music › MICBOL Player › Notes › [folderName] as "01 Title.m4a" and into the folder's list.
  Future<void> make({
    required String title,
    required String text,
    required int folderId,
    required String folderName,
  }) async {
    if (state.busy) return;
    final clean = cleanFileName(title).isEmpty ? AppStrings.notesDefaultName : cleanFileName(title);
    final all = parseNotes(text);
    if (wordCount(all) == 0) {
      state = NotesMakeState(phase: NotesPhase.failed, title: clean, problem: 'nothing_to_say');
      return;
    }
    final voice = ref.read(notesVoiceProvider);
    final speed = ref.read(notesSpeedProvider);
    final work = ref.read(saveWorkProvider);
    final db = ref.read(appDatabaseProvider);
    final pieces = splitIntoParts(all, speed: speed);
    _cancelled = false;
    _shownPercent = -1;
    state = NotesMakeState(
      phase: NotesPhase.making,
      title: clean,
      folderName: folderName,
      parts: pieces.length,
      startedAt: DateTime.now(),
    );
    unawaited(work.start(clean, voice: true)); // keeps it going when the app is minimised or the screen is off

    try {
      final workDir = await ref.read(notesWorkFolderProvider)();
      Directory(workDir).createSync(recursive: true);
      final voiceFolder = await ref.read(voiceFilesProvider).folder();
      var number = 1;
      try {
        number = await db.nextFolderNumber(folderId);
      } on Object {
        // numbering only
      }
      for (var i = 0; i < pieces.length; i++) {
        if (!ref.mounted || _cancelled) throw const _Stop('cancelled');
        final name = pieces.length == 1 ? clean : AppStrings.notesPartName(clean, i + 1);
        state = state.copyWith(phase: NotesPhase.making, part: i + 1, done: 0, total: 0, saveFraction: 0);
        _wav = p.join(workDir, 'notes_${DateTime.now().millisecondsSinceEpoch}.wav');
        final length = await _speak(
          SpeechJob(folder: voiceFolder, parts: pieces[i], speaker: voice.speaker, speed: speed, wavPath: _wav),
        );
        if (!ref.mounted || _cancelled) throw const _Stop('cancelled');
        final saved = await _toMusic(name, length, folderName, number);
        _deleteWav();
        try {
          // The folder may have been removed while this was being made: then the audio goes without a folder.
          final stillThere = await db.notesFolderById(folderId) != null;
          await db.addSavedClip(
            uri: saved.uri,
            name: name,
            duration: saved.duration,
            sizeBytes: saved.sizeBytes,
            inMusic: saved.inMusic,
            isNotes: true,
            folderId: stillThere ? folderId : null,
            folderNumber: stillThere ? number : null,
          );
        } on Object {
          // The file is in Music; only the list entry is missing.
        }
        number++;
        if (!ref.mounted) return;
        state = NotesMakeState(
          phase: NotesPhase.making,
          title: clean,
          folderName: folderName,
          part: i + 1,
          parts: pieces.length,
          startedAt: state.startedAt,
          results: [...state.results, saved],
        );
      }
      unawaited(work.stop(clean, _away ? 'saved' : 'quiet'));
      if (!ref.mounted) return;
      state = NotesMakeState(
        phase: NotesPhase.done,
        title: clean,
        folderName: folderName,
        parts: pieces.length,
        part: pieces.length,
        results: state.results,
      );
    } on _Stop catch (e) {
      _fail(clean, e.code);
    } on Object {
      _fail(clean, 'failed');
    }
  }

  /// Speaks one part into [SpeechJob.wavPath]; returns its length.
  Future<Duration> _speak(SpeechJob job) async {
    final task = _speech = ref.read(speechMakerProvider).make(job);
    final finished = Completer<Duration>();
    final sub = task.events.listen(
      (event) {
        if (finished.isCompleted) return;
        if (!ref.mounted) return finished.completeError(const _Stop('cancelled'));
        switch (event) {
          case SpeechProgress(:final done, :final total):
            state = state.copyWith(done: done, total: total);
            _notify();
          case SpeechDone(:final length):
            finished.complete(length);
          case SpeechFailed(:final code):
            finished.completeError(_Stop(code));
        }
      },
      onError: (Object _) {
        if (!finished.isCompleted) finished.completeError(const _Stop('failed'));
      },
      onDone: () {
        if (!finished.isCompleted) finished.completeError(const _Stop('failed'));
      },
    );
    try {
      return await finished.future;
    } finally {
      _speech = null;
      unawaited(sub.cancel());
    }
  }

  /// The WAV becomes a small M4A (64 kbps, fine for a voice) in the folder in Music.
  Future<MakeDone> _toMusic(String name, Duration length, String folderName, int number) async {
    state = state.copyWith(phase: NotesPhase.saving, done: state.total, saveFraction: 0);
    final task = _save = ref
        .read(clipMakerProvider)
        .make(
          parts: [ExportSpec(uri: Uri.file(_wav).toString(), start: Duration.zero, end: length)],
          name: '${number.toString().padLeft(2, '0')} $name',
          quality: ExportQuality.small,
          folder: notesMusicFolder(folderName),
        );
    final finished = Completer<MakeDone>();
    final sub = task.events.listen(
      (event) {
        if (finished.isCompleted) return;
        if (!ref.mounted) return finished.completeError(const _Stop('cancelled'));
        switch (event) {
          case MakeProgress(:final fraction):
            state = state.copyWith(saveFraction: fraction);
            _notify();
          case MakeDone():
            finished.complete(event);
          case MakeFailed(:final problem):
            finished.completeError(
              _Stop(switch (problem) {
                MakeProblem.cancelled => 'cancelled',
                MakeProblem.storageFull => 'storage_full',
                MakeProblem.failed => 'failed',
              }),
            );
        }
      },
      onError: (Object _) {
        if (!finished.isCompleted) finished.completeError(const _Stop('failed'));
      },
      onDone: () {
        if (!finished.isCompleted) finished.completeError(const _Stop('failed'));
      },
    );
    try {
      return await finished.future;
    } finally {
      _save = null;
      unawaited(sub.cancel());
    }
  }

  void _notify() {
    final percent = (state.fraction * 100).floor();
    if (percent == _shownPercent) return;
    _shownPercent = percent;
    final title = state.parts > 1 ? AppStrings.notesPartOf(state.title, state.part, state.parts) : state.title;
    unawaited(ref.read(saveWorkProvider).progress(title, percent));
  }

  void _fail(String title, String code) {
    _deleteWav();
    final cancelled = code == 'cancelled' || _cancelled;
    unawaited(ref.read(saveWorkProvider).stop(title, cancelled || !_away ? 'cancelled' : 'failed'));
    if (!ref.mounted) return;
    // Parts already made stay in the folder.
    state = cancelled
        ? const NotesMakeState()
        : NotesMakeState(phase: NotesPhase.failed, title: title, problem: code, results: state.results);
  }

  void _deleteWav() {
    try {
      if (_wav.isNotEmpty && File(_wav).existsSync()) File(_wav).deleteSync();
    } on Object {
      // already gone
    }
  }

  void cancel() {
    if (!state.busy) return;
    _cancelled = true;
    _speech?.cancel();
    _save?.cancel();
  }

  /// Back to the start after "done" or a problem.
  void reset() {
    if (!state.busy) state = const NotesMakeState();
  }

  static bool get _away {
    try {
      return WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    } on Object {
      return true;
    }
  }
}

/// Where a folder's audio goes inside Music › MICBOL Player.
String notesMusicFolder(String folderName) =>
    'Notes/${cleanFileName(folderName).isEmpty ? 'Notes' : cleanFileName(folderName)}';

final notesMakerProvider = NotifierProvider<NotesMaker, NotesMakeState>(NotesMaker.new);

// ---- A short sample of the voice -------------------------------------------------------------------------------

/// Makes the first two sentences as a WAV in the cache and returns its path (null when it couldn't).
Future<String?> makeVoiceSample(Ref ref, String text) async {
  final parts = parseNotes(text);
  if (wordCount(parts) == 0) return null;
  final voice = ref.read(notesVoiceProvider);
  final speed = ref.read(notesSpeedProvider);
  final workDir = await ref.read(notesWorkFolderProvider)();
  Directory(workDir).createSync(recursive: true);
  final wav = p.join(workDir, 'sample_${voice.id}.wav');
  final task = ref
      .read(speechMakerProvider)
      .make(
        SpeechJob(
          folder: await ref.read(voiceFilesProvider).folder(),
          parts: parts,
          speaker: voice.speaker,
          speed: speed,
          wavPath: wav,
          maxSentences: 2,
        ),
      );
  await for (final event in task.events) {
    if (event is SpeechDone) return wav;
    if (event is SpeechFailed) return null;
  }
  return null;
}

/// "Listen to a sample": the sample's path, made on demand (keyed by the text).
final voiceSampleProvider = FutureProvider.autoDispose.family<String?, String>(
  (ref, text) => makeVoiceSample(ref, text),
);
