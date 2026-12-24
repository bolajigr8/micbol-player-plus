import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../utils/formatters.dart';
import '../../player/providers/player_controller.dart';
import '../../video/providers/video_session.dart';
import '../data/editor_services.dart';
import '../logic/edit_list.dart';
import '../logic/wave_bars.dart';

/// What to open in the editor (from the Cut tab, a song's menu, Now playing, a bookmark or a video).
class EditorRequest {
  const EditorRequest({
    required this.uri,
    required this.title,
    this.duration,
    this.isVideo = false,
    this.selectStart,
    this.selectEnd,
  });

  final String uri;
  final String title;

  /// From the library; null = read from the file.
  final Duration? duration;
  final bool isVideo;

  /// A first selection (A–B repeat range, a bookmark). Null = the whole file.
  final Duration? selectStart;
  final Duration? selectEnd;
}

enum EditorStage { loading, ready, failed }

/// The Start or the End mark.
enum Marker { start, end }

/// Everything the editor screen shows. All times are on the RESULT's timeline (what is heard after the edits).
class EditorView {
  const EditorView({
    this.stage = EditorStage.loading,
    this.title = '',
    this.history,
    this.peaks = const [],
    this.details = const [],
    this.drawing = false,
    this.selStart = Duration.zero,
    this.selEnd = Duration.zero,
    this.playhead = Duration.zero,
    this.active = Marker.start,
    this.playing = false,
    this.playingPart = false,
    this.winStart = Duration.zero,
    this.winLength = Duration.zero,
    this.message,
    this.messageId = 0,
    this.joining = false,
    this.changedSinceSave = false,
    this.failure,
  });

  final EditorStage stage;

  final String title;
  final EditHistory? history;

  /// Waveform of each source (same order as `edit.sources`).
  final List<Float32List?> peaks;

  /// A closer look at the zoomed part of each source (same order), null = not needed or not read yet.
  final List<WaveDetail?> details;

  /// The picture of the sound is still being drawn (everything already works).
  final bool drawing;
  final Duration selStart;
  final Duration selEnd;
  final Duration playhead;
  final Marker active;
  final bool playing;

  /// Playing only the selected part ("Play this part").
  final bool playingPart;

  /// The part of the result shown in the big waveform (zoom).
  final Duration winStart;
  final Duration winLength;

  /// A short note under the waveform ("Kept 2:10.5. Ready to save."); [messageId] changes with each one.
  final String? message;
  final int messageId;

  /// Reading a file that is being joined.
  final bool joining;

  /// There are edits that were not saved yet (asked before leaving).
  final bool changedSinceSave;

  /// Why the file couldn't be opened (stage failed).
  final String? failure;

  bool get isReady => stage == EditorStage.ready && history != null;
  EditState get edit => history!.current;
  Duration get length => history == null ? Duration.zero : edit.length;
  Duration get selection => selEnd - selStart;

  /// The Start / End marks hold less than everything (the Save screen then asks what to save).
  bool get hasMarkedPart =>
      selStart > const Duration(milliseconds: 50) || length - selEnd > const Duration(milliseconds: 50);
  bool get canUndo => history?.canUndo ?? false;
  bool get canRedo => history?.canRedo ?? false;

  EditorView copyWith({
    EditorStage? stage,
    String? title,
    EditHistory? history,
    List<Float32List?>? peaks,
    List<WaveDetail?>? details,
    bool? drawing,
    Duration? selStart,
    Duration? selEnd,
    Duration? playhead,
    Marker? active,
    bool? playing,
    bool? playingPart,
    Duration? winStart,
    Duration? winLength,
    String? message,
    bool clearMessage = false,
    bool? joining,
    bool? changedSinceSave,
    String? failure,
  }) => EditorView(
    stage: stage ?? this.stage,
    title: title ?? this.title,
    history: history ?? this.history,
    peaks: peaks ?? this.peaks,
    details: details ?? this.details,
    drawing: drawing ?? this.drawing,
    selStart: selStart ?? this.selStart,
    selEnd: selEnd ?? this.selEnd,
    playhead: playhead ?? this.playhead,
    active: active ?? this.active,
    playing: playing ?? this.playing,
    playingPart: playingPart ?? this.playingPart,
    winStart: winStart ?? this.winStart,
    winLength: winLength ?? this.winLength,
    message: clearMessage ? null : (message ?? this.message),
    messageId: message != null ? messageId + 1 : messageId,
    joining: joining ?? this.joining,
    changedSinceSave: changedSinceSave ?? this.changedSinceSave,
    failure: failure ?? this.failure,
  );
}

/// One piece of the preview: [piece] of a file, starting at [at] on the result's timeline.
class _PlanPart {
  const _PlanPart(this.piece, this.at);

  final Segment piece;
  final Duration at;
}

/// The editor's brain. One editor at a time; closed (and its player let go) when the editor screen closes.
class EditorController extends Notifier<EditorView> {
  EditorPlayer? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  WaveTask? _wave;
  EditorRequest? _request;
  bool _drawingPaused = false;
  WaveTask? _joinWave;
  WaveTask? _detailWave;
  Timer? _detailTimer;
  int _detailNumber = 0;
  int _openNumber = 0;

  // Preview plan.
  List<_PlanPart>? _plan;
  int _planIndex = 0;
  Duration _planEnd = Duration.zero;
  bool _loadingPart = false;

  /// The plan index whose end was already handled.
  int _endedIndex = -1;

  /// Safety net: started when the position reaches a part's end; moves on if "finished" doesn't come.
  Timer? _endTimer;

  /// Smallest zoom window.
  static const Duration minWindow = Duration(seconds: 5);

  @override
  EditorView build() {
    ref.onDispose(_close);
    return const EditorView();
  }

  EditorPlayer get _p {
    final existing = _player;
    if (existing != null) return existing;
    final created = ref.read(editorPlayerFactoryProvider)();
    _subs
      ..add(created.positionStream.listen(_onPosition))
      ..add(created.partEndedStream.listen((_) => unawaited(_onPartEnded())))
      ..add(created.errorStream.listen((_) => _onPlayError()));
    return _player = created;
  }

  // ---- Opening ---------------------------------------------------------------------------------------------------

  Future<void> open(EditorRequest request, {bool retry = true}) async {
    final number = ++_openNumber;
    await _stopPlayback();
    _wave?.cancel();
    _request = request;
    _drawingPaused = false;
    state = EditorView(title: request.title);
    // The music (or a video) stops so the preview can be heard.
    unawaited(_pauseOthers());

    // Ready as soon as the length is known; the picture of the sound is drawn while the person already works.
    bool stale() => !ref.mounted || number != _openNumber;
    void ready(Duration length) {
      if (stale() || state.stage != EditorStage.loading) return;
      final duration = length > Duration.zero ? length : (request.duration ?? Duration.zero);
      if (duration < minSelection) {
        state = state.copyWith(stage: EditorStage.failed, failure: AppStrings.editorTooShortFile);
        return;
      }
      final source = EditSource(uri: request.uri, title: request.title, duration: duration, isVideo: request.isVideo);
      var a = request.selectStart ?? Duration.zero;
      var b = request.selectEnd ?? duration;
      a = _clamp(a, Duration.zero, duration);
      b = _clamp(b, Duration.zero, duration);
      if (b - a < minSelection) {
        // Only a start was given (a bookmark): select from there to the end.
        b = duration;
        if (b - a < minSelection) a = Duration.zero;
      }
      final whole = a == Duration.zero && b == duration;
      state = state.copyWith(
        stage: EditorStage.ready,
        history: EditHistory.start(EditState.open(source)),
        peaks: const [null],
        drawing: true,
        selStart: a,
        selEnd: b,
        playhead: a,
        active: Marker.start,
        changedSinceSave: false,
      );
      if (whole) {
        _setWindow(Duration.zero, duration);
      } else {
        // Show the chosen part with a little room around it.
        final room = _max((b - a) * 0.15, const Duration(seconds: 2));
        _setWindow(a - room, (b - a) + room * 2);
      }
    }

    final task = _wave = ref
        .read(waveformSourceProvider)
        .read(
          request.uri,
          knownLength: request.duration,
          onLength: ready,
          onPeaks: (peaks) {
            if (!stale()) _setPeaks(0, peaks);
          },
        );
    try {
      final wave = await task.result;
      ready(wave.duration);
      if (stale() || !state.isReady) return;
      _setPeaks(0, wave.peaks);
      state = state.copyWith(drawing: false);
    } on WaveCancelled {
      return;
    } on WaveFailed catch (e) {
      if (stale()) return;
      if (e.code == 'no_duration') ready(Duration.zero); // the library may know the length
      if (state.isReady) return _pictureFailed();
      if (retry && e.code != 'no_audio') return _openAgain(request, number);
      state = state.copyWith(
        stage: EditorStage.failed,
        failure: e.code == 'no_audio' ? AppStrings.editorNoSound : AppStrings.editorCantOpen,
      );
    } on Object {
      if (stale()) return;
      if (state.isReady) return _pictureFailed();
      if (retry) return _openAgain(request, number);
      state = state.copyWith(stage: EditorStage.failed, failure: AppStrings.editorCantOpen);
    }
  }

  /// While a file is saved, drawing the picture stops: it reads the file with several decoders at once and kept a
  /// save at 0 % on a phone until the app was minimised (phone test round 4). [resumeDrawing] goes on afterwards.
  void pauseDrawing() {
    _detailTimer?.cancel();
    _detailWave?.cancel();
    if (!state.drawing || _wave == null) return;
    _drawingPaused = true;
    final wave = _wave;
    _wave = null;
    wave?.cancel();
  }

  Future<void> resumeDrawing() async {
    if (!_drawingPaused) return;
    _drawingPaused = false;
    final request = _request;
    if (request == null || !ref.mounted || !state.isReady) return;
    final number = _openNumber;
    bool stale() => !ref.mounted || number != _openNumber || !state.isReady;
    final task = _wave = ref
        .read(waveformSourceProvider)
        .read(
          request.uri,
          knownLength: request.duration,
          onLength: (_) {},
          onPeaks: (peaks) {
            if (!stale()) _setPeaks(0, peaks);
          },
        );
    try {
      final wave = await task.result;
      if (stale()) return;
      _setPeaks(0, wave.peaks);
      state = state.copyWith(drawing: false);
    } on WaveCancelled {
      return;
    } on Object {
      if (!stale()) _pictureFailed();
    }
  }

  /// The first read of a file can fail just after the app starts (phone test round 3: "Couldn't open this file",
  /// then it worked the second time). Try once more quietly before saying so.
  Future<void> _openAgain(EditorRequest request, int number) async {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!ref.mounted || number != _openNumber) return;
    await open(request, retry: false);
  }

  /// The file works, only its picture couldn't be drawn.
  void _pictureFailed() {
    state = state.copyWith(drawing: false);
    _say(AppStrings.pictureFailed);
  }

  void _setPeaks(int source, Float32List peaks) {
    if (!state.isReady) return;
    final all = [...state.peaks];
    while (all.length <= source) {
      all.add(null);
    }
    all[source] = peaks;
    state = state.copyWith(peaks: all);
  }

  // ---- A closer look while zoomed in -----------------------------------------------------------------------------

  /// A moment after the window stopped moving.
  void _scheduleDetail() {
    _detailTimer?.cancel();
    _detailTimer = Timer(const Duration(milliseconds: 250), () => unawaited(_readDetails()));
  }

  Future<void> _readDetails() async {
    if (!ref.mounted || !state.isReady) return;
    final number = ++_detailNumber;
    _detailWave?.cancel();
    final edit = state.edit;
    final ranges = <int, (Duration, Duration)>{};
    for (final piece in edit.pieces(state.winStart, state.winStart + state.winLength)) {
      final r = ranges[piece.source];
      ranges[piece.source] = r == null ? (piece.start, piece.end) : (_min(r.$1, piece.start), _max(r.$2, piece.end));
    }
    for (final MapEntry(key: i, value: (from, to)) in ranges.entries) {
      final source = edit.sources[i];
      final length = source.duration;
      if (to <= from || length <= Duration.zero) continue;
      final overview = i < state.peaks.length ? state.peaks[i] : null;
      if (overview == null && (to - from) * 2 > length) continue; // the whole picture is on its way
      if (overview != null && WaveDetail(Duration.zero, length, overview).pointsIn(from, to) >= enoughPeaks) continue;
      final have = i < state.details.length ? state.details[i] : null;
      if (have != null && have.covers(from, to) && have.pointsIn(from, to) >= enoughPeaks) continue;
      // A little more on both sides, so small moves need no new reading.
      final room = (to - from) * 0.25;
      final a = _max(from - room, Duration.zero);
      final b = _min(to + room, length);
      try {
        final task = _detailWave = ref.read(waveformSourceProvider).readPart(source.uri, a, b);
        final wave = await task.result;
        if (!ref.mounted || number != _detailNumber || !state.isReady) return;
        final all = [...state.details];
        while (all.length <= i) {
          all.add(null);
        }
        all[i] = WaveDetail(a, b, wave.peaks);
        state = state.copyWith(details: all);
      } on Object {
        if (!ref.mounted || number != _detailNumber) return; // the rough picture stays
      }
    }
  }

  Future<void> _pauseOthers() async {
    try {
      if (ref.read(playerControllerProvider).playing) await ref.read(playerControllerProvider.notifier).pause();
      if (ref.read(videoSessionProvider).playing) await ref.read(videoSessionProvider.notifier).pause();
    } on Object {
      // Nothing playing that can be paused.
    }
  }

  // ---- Marks -----------------------------------------------------------------------------------------------------

  void setActive(Marker marker) {
    if (!state.isReady) return;
    state = state.copyWith(active: marker);
  }

  /// Moves a mark. [quiet]: while dragging (no messages, no jumping of the window).
  bool setMarker(Marker marker, Duration value, {bool quiet = false}) {
    if (!state.isReady) return false;
    final v = _round(_clamp(value, Duration.zero, state.length));
    if (marker == Marker.start && state.selEnd - v < minSelection) {
      if (!quiet) _say(AppStrings.startBeforeEnd(formatDuration(state.selEnd, tenths: true)));
      return false;
    }
    if (marker == Marker.end && v - state.selStart < minSelection) {
      if (!quiet) _say(AppStrings.endAfterStart(formatDuration(state.selStart, tenths: true)));
      return false;
    }
    state = marker == Marker.start
        ? state.copyWith(selStart: v, active: marker, clearMessage: !quiet)
        : state.copyWith(selEnd: v, active: marker, clearMessage: !quiet);
    if (!quiet) {
      _showInWindow(v);
      // Hear the new spot when nothing is playing (the playhead jumps there).
      if (!state.playing) {
        _plan = null;
        state = state.copyWith(playhead: v);
      }
    }
    return true;
  }

  /// A time typed in the Start / End box. False (and a message) when it isn't a usable time.
  bool typed(Marker marker, String text) {
    if (!state.isReady) return false;
    final value = parseTypedTime(text.replaceAll(',', '.'));
    if (value == null || value > state.length) {
      _say(AppStrings.typeTimeHint);
      return false;
    }
    final ok = setMarker(marker, value);
    if (ok) {
      _say(AppStrings.jumpedTo(formatDuration(value, tenths: true)));
      // The playing line goes there too, also while playing (phone test round 3).
      unawaited(seekTo(value));
    }
    return ok;
  }

  /// −1 s / −0.1 s / +0.1 s / +1 s on the active mark.
  void nudge(Duration delta) {
    if (!state.isReady) return;
    final marker = state.active;
    final now = marker == Marker.start ? state.selStart : state.selEnd;
    setMarker(marker, now + delta);
  }

  /// "Start here" / "End here": the mark goes to the playhead.
  void markHere(Marker marker) => setMarker(marker, state.playhead);

  // ---- Playhead and preview --------------------------------------------------------------------------------------

  /// Moves the playhead (tap on the waveform, ±10 s). Keeps playing from there if it was playing.
  Future<void> seekTo(Duration t) async {
    if (!state.isReady) return;
    final target = _clamp(t, Duration.zero, state.length);
    state = state.copyWith(playhead: target);
    _showInWindow(target);
    if (state.playing) {
      await _playFrom(target, state.playingPart ? state.selEnd : state.length, part: state.playingPart);
    } else {
      _plan = null; // play starts from the new place
    }
  }

  Future<void> skip(Duration delta) => seekTo(state.playhead + delta);

  /// The big play button: from the playhead on (to the end of the result).
  Future<void> togglePlay() async {
    if (!state.isReady) return;
    if (state.playing) return _pause();
    if (_plan != null && !state.playingPart) {
      await _p.resume();
      state = state.copyWith(playing: true);
      return;
    }
    final from = state.playhead >= state.length ? Duration.zero : state.playhead;
    await _playFrom(from, state.length, part: false);
  }

  /// "Play this part": the selection from its start.
  Future<void> togglePlayPart() async {
    if (!state.isReady) return;
    if (state.playing && state.playingPart) return _pause();
    await _playFrom(state.selStart, state.selEnd, part: true);
  }

  Future<void> _pause() async {
    _cancelEndTimer();
    await _p.pause();
    state = state.copyWith(playing: false);
  }

  Future<void> _playFrom(Duration from, Duration until, {required bool part}) async {
    final edit = state.edit;
    final pieces = edit.pieces(from, until);
    if (pieces.isEmpty) return;
    final plan = <_PlanPart>[];
    var at = from;
    for (final piece in pieces) {
      plan.add(_PlanPart(piece, at));
      at += piece.length;
    }
    _cancelEndTimer();
    _plan = plan;
    _planIndex = 0;
    _endedIndex = -1;
    _planEnd = until;
    state = state.copyWith(playing: true, playingPart: part, playhead: from);
    try {
      await ref.read(audioFocusProvider).activate();
    } on Object {
      // Plays anyway.
    }
    await _p.setGain(edit.volume);
    await _loadPart();
  }

  Future<void> _loadPart() async {
    final plan = _plan;
    if (plan == null || _planIndex >= plan.length) return;
    final part = plan[_planIndex];
    _loadingPart = true;
    try {
      await _p.playPart(state.edit.sources[part.piece.source].uri, part.piece.start, part.piece.end);
    } finally {
      _loadingPart = false;
    }
  }

  void _onPosition(Duration position) {
    final plan = _plan;
    if (plan == null || _loadingPart || !state.playing || _planIndex >= plan.length) return;
    final part = plan[_planIndex];
    // A late reading from the part before: ignore.
    if (position < part.piece.start - const Duration(milliseconds: 300) ||
        position > part.piece.end + const Duration(milliseconds: 300)) {
      return;
    }
    final inside = _clamp(position - part.piece.start, Duration.zero, part.piece.length);
    final t = part.at + inside;
    state = state.copyWith(playhead: t);
    // Safety net: at the part's end, go on even if the player doesn't report "finished".
    if (position >= part.piece.end - const Duration(milliseconds: 40) && _endTimer == null) {
      final index = _planIndex;
      _endTimer = Timer(const Duration(milliseconds: 600), () {
        _endTimer = null;
        if (ref.mounted && _plan == plan && _planIndex == index && state.playing) unawaited(_onPartEnded());
      });
    }
    // Follow the playhead: turn the page when it leaves the window.
    if (t > state.winStart + state.winLength || t < state.winStart) {
      _setWindow(t - state.winLength * 0.1, state.winLength);
    }
  }

  Future<void> _onPartEnded() async {
    final plan = _plan;
    if (plan == null || _loadingPart || !state.playing || _endedIndex == _planIndex) return;
    _cancelEndTimer();
    _endedIndex = _planIndex;
    _planIndex++;
    if (_planIndex < plan.length) return _loadPart();
    _plan = null;
    final end = _planEnd;
    final wasPart = state.playingPart;
    state = state.copyWith(playing: false, playingPart: false, playhead: wasPart ? state.selStart : end);
  }

  void _onPlayError() {
    if (!state.playing) return;
    _plan = null;
    state = state.copyWith(playing: false, playingPart: false);
    _say(AppStrings.editorCantPlay);
  }

  void _cancelEndTimer() {
    _endTimer?.cancel();
    _endTimer = null;
  }

  Future<void> _stopPlayback() async {
    _cancelEndTimer();
    _plan = null;
    if (state.playing) state = state.copyWith(playing: false, playingPart: false);
    final player = _player;
    if (player != null) await player.stop();
  }

  // ---- Zoom ------------------------------------------------------------------------------------------------------

  void zoomIn() {
    if (!state.isReady) return;
    final focus = _focusPoint();
    final next = _max(state.winLength * 0.5, _min(minWindow, state.length));
    _setWindow(focus - next * 0.5, next);
  }

  void zoomOut() {
    if (!state.isReady) return;
    final focus = state.winStart + state.winLength * 0.5;
    final next = state.winLength * 2;
    _setWindow(focus - next * 0.5, next);
  }

  /// Shows the whole result.
  void zoomAll() {
    if (!state.isReady) return;
    _setWindow(Duration.zero, state.length);
  }

  /// Moves the window (drag on the waveform, tap on the whole-file strip).
  void showFrom(Duration start) {
    if (!state.isReady) return;
    _setWindow(start, state.winLength);
  }

  /// Zoom from a pinch: [factor] > 1 = closer, around [focus].
  void zoomBy(double factor, Duration focus) {
    if (!state.isReady || factor <= 0) return;
    final next = _clamp(state.winLength * (1 / factor), _min(minWindow, state.length), state.length);
    final ratio = state.winLength.inMicroseconds == 0
        ? 0.5
        : (focus - state.winStart).inMicroseconds / state.winLength.inMicroseconds;
    _setWindow(focus - next * ratio, next);
  }

  Duration _focusPoint() {
    final mark = state.active == Marker.start ? state.selStart : state.selEnd;
    final inWindow = mark >= state.winStart && mark <= state.winStart + state.winLength;
    return inWindow ? mark : state.winStart + state.winLength * 0.5;
  }

  void _showInWindow(Duration t) {
    if (t < state.winStart || t > state.winStart + state.winLength) {
      _setWindow(t - state.winLength * (1 / 3), state.winLength);
    }
  }

  void _setWindow(Duration start, Duration length) {
    final total = state.length;
    final len = _clamp(length, _min(minWindow, total), total);
    final from = _clamp(start, Duration.zero, total - len);
    state = state.copyWith(winStart: from, winLength: len);
    _scheduleDetail();
  }

  // ---- Edits -----------------------------------------------------------------------------------------------------

  /// "Keep this part".
  Future<void> keepPart() async {
    if (!state.isReady) return;
    final kept = state.selection;
    await _apply(
      () => state.edit.keep(state.selStart, state.selEnd),
      AppStrings.keptPart(formatDuration(kept, tenths: true)),
    );
  }

  /// "Cut this out".
  Future<void> cutPart() async {
    if (!state.isReady) return;
    final removed = state.selection;
    final joinAt = state.selStart;
    final ok = await _apply(
      () => state.edit.cutOut(state.selStart, state.selEnd),
      AppStrings.cutOutPart(formatDuration(removed, tenths: true)),
    );
    // The playhead waits just before the join so a tap on play lets you hear it.
    if (ok) {
      final t = _clamp(joinAt - const Duration(seconds: 2), Duration.zero, state.length);
      state = state.copyWith(playhead: t);
      _showInWindow(t);
    }
  }

  /// Fade in / out and volume of the result (one undo step).
  Future<void> setSound({required Duration fadeIn, required Duration fadeOut, required double volume}) async {
    if (!state.isReady) return;
    final e = state.edit;
    final fadesChanged = fadeIn != e.fadeIn || fadeOut != e.fadeOut;
    if (!fadesChanged && volume == e.volume) return;
    await _apply(
      () => e.withFades(fadeIn: fadeIn, fadeOut: fadeOut).withVolume(volume),
      fadesChanged ? AppStrings.fadesSet : AppStrings.volumeSet(volume),
      keepView: true,
    );
  }

  /// "Join a file": its whole sound goes at the end.
  Future<void> join(EditorRequest file) async {
    if (!state.isReady || state.joining) return;
    await _stopPlayback();
    state = state.copyWith(joining: true, clearMessage: true);
    final opened = _openNumber;
    final lengthKnown = Completer<Duration>();
    int? index; // where the new file sits in the edit's sources, once it is joined
    final task = _joinWave = ref
        .read(waveformSourceProvider)
        .read(
          file.uri,
          knownLength: file.duration,
          onLength: (length) {
            if (!lengthKnown.isCompleted) lengthKnown.complete(length);
          },
          onPeaks: (peaks) {
            final i = index;
            if (i != null && ref.mounted && opened == _openNumber) _setPeaks(i, peaks);
          },
        );
    try {
      final length = await Future.any([lengthKnown.future, task.result.then((w) => w.duration)]);
      if (!ref.mounted || opened != _openNumber) return;
      final duration = length > Duration.zero ? length : (file.duration ?? Duration.zero);
      if (duration < minSelection) {
        state = state.copyWith(joining: false);
        _say(AppStrings.editorTooShortFile);
        return;
      }
      final source = EditSource(uri: file.uri, title: file.title, duration: duration, isVideo: file.isVideo);
      final before = state.length;
      final next = state.edit.join(source);
      index = next.sources.indexOf(source);
      state = state.copyWith(
        joining: false,
        history: state.history!.push(next),
        selStart: before,
        selEnd: next.length,
        playhead: before,
        changedSinceSave: true,
      );
      _setWindow(Duration.zero, next.length);
      _say(AppStrings.joinedFile(file.title));
      final wave = await task.result;
      if (ref.mounted && opened == _openNumber) _setPeaks(index, wave.peaks);
    } on WaveCancelled {
      if (ref.mounted) state = state.copyWith(joining: false);
    } on Object {
      if (!ref.mounted || opened != _openNumber) return;
      if (index != null) return _say(AppStrings.pictureFailed); // joined; only its picture is missing
      state = state.copyWith(joining: false);
      _say(AppStrings.editorCantJoin);
    }
  }

  void undo() {
    if (!state.canUndo) return;
    _moveIn(state.history!.undo(), AppStrings.undone);
  }

  void redo() {
    if (!state.canRedo) return;
    _moveIn(state.history!.redo(), AppStrings.redone);
  }

  void _moveIn(EditHistory history, String note) {
    unawaited(_stopPlayback());
    final length = history.current.length;
    final sameLength = length == state.length;
    state = state.copyWith(history: history, changedSinceSave: true);
    if (!sameLength) {
      state = state.copyWith(selStart: Duration.zero, selEnd: length, playhead: Duration.zero);
      _setWindow(Duration.zero, length);
    }
    _say(note);
  }

  /// Runs one edit; refused edits become a kind message. True when it was done.
  Future<bool> _apply(EditState Function() change, String done, {bool keepView = false}) async {
    final EditState next;
    try {
      next = change();
    } on EditRefused catch (e) {
      _say(switch (e.problem) {
        EditProblem.tooShort => AppStrings.selectionTooShort,
        EditProblem.nothingLeft => AppStrings.nothingWouldBeLeft,
        EditProblem.outside => AppStrings.selectionOutside,
      });
      return false;
    }
    await _stopPlayback();
    state = state.copyWith(history: state.history!.push(next), changedSinceSave: true);
    if (!keepView) {
      state = state.copyWith(selStart: Duration.zero, selEnd: next.length, playhead: Duration.zero);
      _setWindow(Duration.zero, next.length);
    }
    _say(done);
    return true;
  }

  // ---- Other -----------------------------------------------------------------------------------------------------

  void clearMessage() => state = state.copyWith(clearMessage: true);

  /// After a save: leaving needs no question any more.
  void markSaved() => state = state.copyWith(changedSinceSave: false);

  /// Stops the preview (going to the save screen, leaving).
  Future<void> stopPreview() => _stopPlayback();

  void _say(String text) => state = state.copyWith(message: text);

  Future<void> _close() async {
    _openNumber++;
    _cancelEndTimer();
    _wave?.cancel();
    _joinWave?.cancel();
    _detailTimer?.cancel();
    _detailWave?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final player = _player;
    _player = null;
    if (player != null) await player.dispose();
  }

  static Duration _round(Duration d) => Duration(milliseconds: (d.inMicroseconds / 1000).round());
  static Duration _clamp(Duration v, Duration lo, Duration hi) => v < lo ? lo : (v > hi ? hi : v);
  static Duration _max(Duration a, Duration b) => a > b ? a : b;
  static Duration _min(Duration a, Duration b) => a < b ? a : b;
}

final editorProvider = NotifierProvider.autoDispose<EditorController, EditorView>(EditorController.new);
