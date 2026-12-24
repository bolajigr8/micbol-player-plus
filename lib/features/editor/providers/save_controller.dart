import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/platform/platform_providers.dart';
import '../data/editor_services.dart';
import '../logic/edit_list.dart';
import 'editor_controller.dart';

enum SavePhase { form, saving, done, failed }

class SaveView {
  const SaveView({
    this.phase = SavePhase.form,
    this.progress = 0,
    this.startedAt,
    this.name = '',
    this.expected = Duration.zero,
    this.result,
    this.problem,
  });

  final SavePhase phase;

  /// 0..1 while saving.
  final double progress;
  final DateTime? startedAt;

  /// The name it is saved under (without ".m4a").
  final String name;

  /// How long the new file should be.
  final Duration expected;
  final MakeDone? result;
  final MakeProblem? problem;

  /// The saved file's length is more than a second off what was asked (a damaged source file, usually).
  bool get lengthIsOff {
    final r = result;
    if (r == null || r.duration <= Duration.zero) return false;
    return (r.duration - expected).abs() > const Duration(seconds: 1);
  }

  /// About how long the rest takes (null until it can be guessed).
  Duration? timeLeft(DateTime now) {
    final started = startedAt;
    if (started == null || progress < 0.05 || progress >= 1) return null;
    final spent = now.difference(started);
    return spent * ((1 - progress) / progress);
  }
}

/// The Save screen: makes the new file from the editor's edit list, saves it in Music, adds it to "My edits".
class SaveController extends Notifier<SaveView> {
  MakeTask? _task;
  StreamSubscription<MakeEvent>? _sub;
  int _shownPercent = -1;
  String _savingName = '';

  @override
  SaveView build() {
    final work = ref.read(saveWorkProvider);
    final editor = ref.read(editorProvider.notifier);
    ref.onDispose(() {
      unawaited(editor.resumeDrawing());
      if (_task != null) unawaited(work.stop(_savingName, 'cancelled'));
      _task?.cancel();
      unawaited(_sub?.cancel());
    });
    return const SaveView();
  }

  /// Starts saving. [whatsappStatus] keeps only the first 90 seconds. [onlyMarked]: only the part between the Start
  /// and End marks, even when "Keep this part" wasn't pressed (phone test round 3: the whole video was saved).
  void save({
    required String name,
    required ExportQuality quality,
    required bool whatsappStatus,
    bool onlyMarked = false,
  }) {
    final editor = ref.read(editorProvider);
    if (!editor.isReady || state.phase == SavePhase.saving) return;
    final clean = cleanFileName(name).isEmpty ? suggestedClipName(editor.title) : cleanFileName(name);
    var edit = editor.edit;
    if (onlyMarked && editor.hasMarkedPart) {
      try {
        edit = edit.keep(editor.selStart, editor.selEnd);
      } on EditRefused {
        // The marks can't be used: everything is saved, as before.
      }
    }
    final parts = edit.exportSpecs(
      limit: whatsappStatus ? whatsappStatusLimit : null,
      exact: quality == ExportQuality.original,
    );
    final expected = parts.fold(Duration.zero, (sum, s) => sum + s.length);
    unawaited(ref.read(editorProvider.notifier).stopPreview());
    ref.read(editorProvider.notifier).pauseDrawing(); // the save gets the phone's full attention
    final work = ref.read(saveWorkProvider);
    _shownPercent = -1;
    _savingName = clean;
    unawaited(work.start(clean)); // the notification keeps the save going when the app is minimised
    final task = _task = ref.read(clipMakerProvider).make(parts: parts, name: clean, quality: quality);
    state = SaveView(phase: SavePhase.saving, startedAt: DateTime.now(), name: clean, expected: expected);
    _sub = task.events.listen((event) async {
      if (!ref.mounted) return;
      switch (event) {
        case MakeProgress(:final fraction):
          final percent = (fraction * 100).floor();
          if (percent != _shownPercent) {
            _shownPercent = percent;
            unawaited(work.progress(clean, percent));
          }
          state = SaveView(
            phase: SavePhase.saving,
            progress: fraction,
            startedAt: state.startedAt,
            name: clean,
            expected: expected,
          );
        case MakeDone():
          _task = null;
          try {
            await ref
                .read(appDatabaseProvider)
                .addSavedClip(
                  uri: event.uri,
                  name: clean,
                  duration: event.duration,
                  sizeBytes: event.sizeBytes,
                  inMusic: event.inMusic,
                );
          } on Object {
            // The file is saved; only the "My edits" entry is missing.
          }
          unawaited(work.stop(clean, _away ? 'saved' : 'quiet'));
          if (!ref.mounted) return;
          ref.read(editorProvider.notifier).markSaved();
          unawaited(ref.read(editorProvider.notifier).resumeDrawing());
          state = SaveView(phase: SavePhase.done, progress: 1, name: clean, expected: expected, result: event);
        case MakeFailed(:final problem):
          _task = null;
          unawaited(ref.read(editorProvider.notifier).resumeDrawing());
          unawaited(work.stop(clean, problem == MakeProblem.cancelled || !_away ? 'cancelled' : 'failed'));
          state = SaveView(
            phase: problem == MakeProblem.cancelled ? SavePhase.form : SavePhase.failed,
            name: clean,
            expected: expected,
            problem: problem,
          );
      }
    });
  }

  /// The app is not on screen: then a short "Saved" / "Couldn't save" notification is left.
  static bool get _away {
    try {
      return WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    } on Object {
      return true; // no app around it (tests)
    }
  }

  void cancel() {
    if (state.phase == SavePhase.saving) _task?.cancel();
  }

  /// "Try again" / back to the choices.
  void backToForm() => state = SaveView(name: state.name);
}

final saveProvider = NotifierProvider.autoDispose<SaveController, SaveView>(SaveController.new);
