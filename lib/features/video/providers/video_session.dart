import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/file_picker_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../library/providers/library_providers.dart';
import '../../player/data/error_gate.dart';
import '../../player/data/player_rules.dart';
import '../../player/providers/last_session.dart';
import '../../player/providers/player_controller.dart';
import '../../player/services/audio_focus.dart';
import '../../player/services/audio_handler.dart';
import '../data/video_rules.dart';
import '../services/video_engine.dart';
import 'video_settings.dart';

/// One video engine for the app, made the first time a video opens.
final videoEngineProvider = Provider<VideoEngine>((ref) {
  final engine = MediaKitVideoEngine();
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

/// Position of the video (many times a second): only the time bar listens.
final videoPositionProvider = StreamProvider<Duration>((ref) => ref.watch(videoEngineProvider).positionStream);

/// What happened with "Choose a subtitle file".
enum SubtitleFileResult { added, cancelled, notSubtitle, unreadable }

class VideoSessionState {
  const VideoSessionState({
    this.items = const [],
    this.index = 0,
    this.active = false,
    this.playing = false,
    this.buffering = false,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.fit = VideoFit.fit,
    this.tracks = const VideoTracks(),
    this.subtitleDelay = Duration.zero,
    this.videoSize,
    this.inPip = false,
    this.ended = false,
    this.errorCount = 0,
  });

  /// The list the video was opened from (its folder): next / previous move in it.
  final List<QueueItem> items;
  final int index;

  /// A video screen is open.
  final bool active;
  final bool playing;
  final bool buffering;
  final Duration duration;
  final double speed;
  final VideoFit fit;
  final VideoTracks tracks;
  final Duration subtitleDelay;

  /// Picture size in pixels (null until known).
  final Size? videoSize;

  /// Shown in the small floating window.
  final bool inPip;

  /// The last video finished.
  final bool ended;

  /// Goes up once per video that can't be played (the screen shows a message).
  final int errorCount;

  QueueItem? get current => items.isEmpty ? null : items[index];
  bool get hasNext => index < items.length - 1;
  bool get hasPrevious => index > 0;

  VideoSessionState copyWith({
    List<QueueItem>? items,
    int? index,
    bool? active,
    bool? playing,
    bool? buffering,
    Duration? duration,
    double? speed,
    VideoFit? fit,
    VideoTracks? tracks,
    Duration? subtitleDelay,
    Size? videoSize,
    bool clearVideoSize = false,
    bool? inPip,
    bool? ended,
    int? errorCount,
  }) => VideoSessionState(
    items: items ?? this.items,
    index: index ?? this.index,
    active: active ?? this.active,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    duration: duration ?? this.duration,
    speed: speed ?? this.speed,
    fit: fit ?? this.fit,
    tracks: tracks ?? this.tracks,
    subtitleDelay: subtitleDelay ?? this.subtitleDelay,
    videoSize: clearVideoSize ? null : (videoSize ?? this.videoSize),
    inPip: inPip ?? this.inPip,
    ended: ended ?? this.ended,
    errorCount: errorCount ?? this.errorCount,
  );
}

/// Everything the video screen does. Widgets only call these methods.
class VideoSession extends Notifier<VideoSessionState> {
  static const Duration _saveEvery = Duration(seconds: 5);

  VideoEngine get _engine => ref.read(videoEngineProvider);
  AppDatabase get _db => ref.read(appDatabaseProvider);

  DateTime _lastSaved = DateTime.fromMillisecondsSinceEpoch(0);
  bool _pausedByFocus = false;
  bool? _autoPipSent;
  int _openTicket = 0;

  /// Goes up with every [start]: a slow [close] of the previous screen must not stop the new video.
  int _sessionNumber = 0;
  int _itemNumber = 0;
  // The folder of a video moves up in the Videos tab only after about 10 seconds of watching, not on a tap.
  int _visitedFor = -1;
  Duration _watched = Duration.zero;
  Duration? _lastPosition;
  /// Errors are told only when the video doesn't play on (see ErrorGate), once per video.
  late final ErrorGate _errors = ErrorGate(() {
    if (ref.mounted && state.active) state = state.copyWith(errorCount: state.errorCount + 1);
  });

  @override
  VideoSessionState build() {
    final engine = ref.watch(videoEngineProvider);
    final focus = ref.watch(audioFocusProvider);
    final window = ref.watch(videoWindowProvider);
    final subs = <StreamSubscription<Object?>>[
      engine.playingStream.listen(_onPlaying),
      engine.bufferingStream.listen((b) => state = state.copyWith(buffering: b)),
      engine.durationStream.listen((d) {
        if (d > Duration.zero && d != state.duration) {
          state = state.copyWith(duration: d);
          _publish();
        }
      }),
      engine.positionStream.listen((position) {
        _correctShownPlace(position);
        _errors.position(position);
        _countWatching(position);
        unawaited(_saveResume());
      }),
      engine.endedStream.listen((_) => unawaited(_onEnded())),
      engine.errorStream.listen((_) => _onError()),
      engine.tracksStream.listen((t) => state = state.copyWith(tracks: t)),
      engine.sizeStream.listen((s) {
        state = state.copyWith(videoSize: s);
        _autoPipSent = null; // send the new shape
        unawaited(_updateAutoPip());
      }),
      focus.events.listen((e) => unawaited(_onFocus(e))),
      window.pipChanges.listen((inPip) => state = state.copyWith(inPip: inPip)),
    ];
    ref.onDispose(() {
      _errors.dispose();
      for (final s in subs) {
        unawaited(s.cancel());
      }
    });
    return const VideoSessionState();
  }

  // ---- Open / close ------------------------------------------------------------------------------------------

  /// One-time start point for the next [_open] ("Back to video" from the music player).
  Duration? _startAt;

  /// Plays [items] from [index]. Music that was playing pauses. [startAt]: where the first one starts
  /// (otherwise its saved place, if any).
  Future<void> start(List<QueueItem> items, int index, {Duration? startAt}) async {
    _startAt = startAt;
    if (items.isEmpty) return;
    _sessionNumber++; // first, before any wait (see close)
    await _saveResume(force: true);
    final music = ref.read(playerControllerProvider);
    if (music.playing) await ref.read(playerControllerProvider.notifier).pause();
    state = VideoSessionState(
      items: items,
      index: index.clamp(0, items.length - 1),
      active: true,
      fit: state.fit,
      errorCount: state.errorCount,
    );
    await _open();
  }

  // ---- Lock screen / notification (phone test round 1) --------------------------------------------------------

  MicbolAudioHandler? get _handler => ref.read(audioHandlerProvider);

  /// The video takes the media session: title, picture, progress bar and buttons on the lock screen.
  void _takeSession() {
    final handler = _handler;
    if (handler == null || !state.active) return;
    handler
      ..videoOwnsSession = true
      ..commands = _VideoButtons(this);
    _publish();
  }

  void _publish() {
    final handler = _handler;
    if (handler == null || !handler.videoOwnsSession || !state.active) return;
    handler.show(
      item: state.current,
      playing: state.playing,
      buffering: state.buffering,
      position: _engine.position,
      duration: state.duration,
      speed: state.speed,
      forwardSeconds: videoSkipStep.inSeconds,
    );
  }

  /// Android moves the lock-screen bar by itself from the last place we sent. A video that continues from its saved
  /// place jumps there just after opening, so send the real place whenever the bar is off.
  void _correctShownPlace(Duration position) {
    final handler = _handler;
    if (handler == null || !handler.videoOwnsSession || !state.active) return;
    final off = (handler.playbackState.value.position - position).abs();
    if (off > const Duration(seconds: 2)) _publish();
  }

  void _giveBackSession() {
    if (!(_handler?.videoOwnsSession ?? false)) return;
    ref.read(playerControllerProvider.notifier).takeBackSession();
  }

  Future<void> _open() async {
    final item = state.current;
    if (item == null) return;
    final ticket = ++_openTicket;
    _itemNumber++;
    _errors.newItem();
    _watched = Duration.zero;
    _lastPosition = null;
    ref.read(lastSessionProvider.notifier).opened(state.items, state.index, video: true);
    final saved = await _db.resumePositions([item.uri]);
    if (ticket != _openTicket || !ref.mounted) return;
    final start = _startAt ?? VideoResumeRules.startFrom(saved[item.uri], item.duration);
    _startAt = null;
    state = state.copyWith(
      ended: false,
      duration: item.duration ?? Duration.zero,
      tracks: const VideoTracks(),
      subtitleDelay: Duration.zero,
      clearVideoSize: true,
    );
    await ref.read(audioFocusProvider).activate();
    await _engine.open(item, start: start);
    await _engine.setSpeed(state.speed);
    await _engine.setSubtitleDelay(Duration.zero);
    if (ticket == _openTicket && ref.mounted) _takeSession();
  }

  /// The video screen closed: remember the place, let go of the file.
  Future<void> close() async {
    if (!state.active) return;
    final closing = _sessionNumber;
    await _saveResume(force: true);
    if (closing != _sessionNumber || !ref.mounted) return; // a new video was opened meanwhile
    _openTicket++;
    _autoPipSent = null;
    await ref.read(videoWindowProvider).setAutoPip(enabled: false);
    if (closing != _sessionNumber || !ref.mounted) return;
    await _engine.stop();
    if (closing != _sessionNumber || !ref.mounted) return;
    ref.read(lastSessionProvider.notifier).refresh();
    state = VideoSessionState(fit: state.fit, errorCount: state.errorCount);
    _giveBackSession();
  }

  // ---- Controls ----------------------------------------------------------------------------------------------

  Future<void> play() async {
    _pausedByFocus = false;
    if (state.ended) {
      state = state.copyWith(ended: false);
      await _engine.seek(Duration.zero);
    }
    await ref.read(audioFocusProvider).activate();
    await _engine.play();
  }

  Future<void> pause() async {
    _pausedByFocus = false;
    await _engine.pause();
  }

  Future<void> togglePlay() => state.playing ? pause() : play();

  Future<void> seek(Duration to) async {
    if (state.ended) state = state.copyWith(ended: false);
    await _engine.seek(clampTime(to, state.duration));
    _publish();
  }

  Future<void> skip(Duration delta) => seek(_engine.position + delta);

  Future<void> next() async {
    if (!state.hasNext) return;
    await _saveResume(force: true);
    state = state.copyWith(index: state.index + 1);
    await _open();
  }

  /// After 3 s: back to the start of this video; otherwise the one before.
  Future<void> previous() async {
    if (_engine.position > previousRestartsAfter || !state.hasPrevious) return seek(Duration.zero);
    await _saveResume(force: true);
    state = state.copyWith(index: state.index - 1);
    await _open();
  }

  Future<void> setSpeed(double speed) async {
    state = state.copyWith(speed: speed);
    await _engine.setSpeed(speed);
    _publish();
  }

  /// Finger held on the video: double speed until it is lifted (the chosen speed stays).
  Future<void> holdFast({required bool on}) => _engine.setSpeed(on ? heldSpeed(state.speed) : state.speed);

  void cycleFit() => state = state.copyWith(fit: state.fit.next);

  Future<void> setSubtitle(String id) => _engine.setSubtitle(id);

  Future<void> setAudioTrack(String id) => _engine.setAudioTrack(id);

  Future<SubtitleFileResult> chooseSubtitleFile() async {
    final PickedSubtitle? picked;
    try {
      picked = await ref.read(filePickerProvider).pickSubtitle();
    } on SubtitleReadError {
      return SubtitleFileResult.unreadable;
    }
    if (picked == null) return SubtitleFileResult.cancelled;
    if (!looksLikeSubtitles(picked.name, picked.text)) return SubtitleFileResult.notSubtitle;
    await _engine.addSubtitleText(picked.text, picked.name);
    return SubtitleFileResult.added;
  }

  /// [steps] × 0.25 s (positive = subtitles later). 0 = back to none.
  Future<void> shiftSubtitles(int steps) async {
    var delay = steps == 0 ? Duration.zero : state.subtitleDelay + subtitleDelayStep * steps;
    if (delay > maxSubtitleDelay) delay = maxSubtitleDelay;
    if (delay < -maxSubtitleDelay) delay = -maxSubtitleDelay;
    state = state.copyWith(subtitleDelay: delay);
    await _engine.setSubtitleDelay(delay);
  }

  /// Opens the small floating window. False when the phone can't.
  Future<bool> enterPip() {
    final size = state.videoSize;
    return ref.read(videoWindowProvider).enterPip(size?.width.round() ?? 16, size?.height.round() ?? 9);
  }

  /// "Play as audio": the sound continues in the music player (screen off, notification), from the same place.
  Future<void> playAsAudio() async {
    final items = state.items;
    final index = state.index;
    if (items.isEmpty) return;
    final position = _engine.position;
    await close();
    await ref.read(playerControllerProvider.notifier).playItems(items, index, startAt: position);
  }

  // ---- Events ------------------------------------------------------------------------------------------------

  void _onPlaying(bool playing) {
    state = state.copyWith(playing: playing);
    _publish();
    if (!playing) unawaited(_saveResume(force: true));
    unawaited(_updateAutoPip());
  }

  /// Small window when leaving the app: only while a video plays and the setting is on.
  Future<void> _updateAutoPip() async {
    final enabled = state.active && state.playing && ref.read(videoSettingsProvider).autoPip;
    if (_autoPipSent == enabled) return;
    _autoPipSent = enabled;
    final size = state.videoSize;
    await ref
        .read(videoWindowProvider)
        .setAutoPip(enabled: enabled, width: size?.width.round() ?? 16, height: size?.height.round() ?? 9);
  }

  /// Settings → Video changed while a video is open.
  void settingsChanged() {
    _autoPipSent = null;
    unawaited(_updateAutoPip());
  }

  Future<void> _onEnded() async {
    final item = state.current;
    if (item == null || !state.active) return;
    if (VideoResumeRules.tracks(state.duration)) await _db.clearResumePoint(item.uri);
    if (state.hasNext) {
      state = state.copyWith(index: state.index + 1);
      await _open();
    } else {
      state = state.copyWith(ended: true, playing: false);
      ref.read(lastSessionProvider.notifier).clear();
    }
  }

  void _onError() {
    if (state.active) _errors.error(_engine.position);
  }

  Future<void> _onFocus(FocusEvent event) async {
    if (!state.active) return;
    switch (event) {
      case FocusEvent.pause:
        if (state.playing) {
          await _engine.pause();
          _pausedByFocus = true;
        }
      case FocusEvent.resume:
        if (_pausedByFocus) {
          _pausedByFocus = false;
          await _engine.play();
        }
      case FocusEvent.noisy:
        _pausedByFocus = false;
        await _engine.pause();
      case FocusEvent.duck:
      case FocusEvent.unduck:
        break; // a short sound from another app: the video keeps its volume
    }
  }

  Future<void> _saveResume({bool force = false}) async {
    final item = state.current;
    if (item == null || !state.active) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSaved) < _saveEvery) return;
    _lastSaved = now;
    final length = state.duration > Duration.zero ? state.duration : (item.duration ?? Duration.zero);
    if (!VideoResumeRules.tracks(length)) return;
    final position = _engine.position;
    if (!state.ended) ref.read(lastSessionProvider.notifier).place(item, position, length);
    final video = QueueItem(
      uri: item.uri,
      title: item.title,
      artist: item.artist,
      album: item.album,
      durationMs: length.inMilliseconds,
      isVideo: true,
    );
    if (VideoResumeRules.shouldSave(position, length)) {
      await _db.saveResumePoint(video, position, length);
    } else if (VideoResumeRules.isFinished(position, length)) {
      await _db.clearResumePoint(item.uri);
    }
  }

  /// Adds up the time really played (jumps from seeking don't count).
  void _countWatching(Duration position) {
    final last = _lastPosition;
    _lastPosition = position;
    final item = state.current;
    if (item == null || _visitedFor == _itemNumber || last == null || !state.playing) return;
    final step = position - last;
    if (step > Duration.zero && step < const Duration(seconds: 2)) _watched += step;
    if (_watched < const Duration(seconds: 10)) return;
    _visitedFor = _itemNumber;
    final entries = ref.read(libraryEntriesProvider(MediaKind.video)).value ?? const <MediaEntry>[];
    final folder = entries.where((e) => e.uri == item.uri).firstOrNull?.folderPath;
    if (folder != null) unawaited(ref.read(videoFolderVisitsProvider.notifier).visit(folder));
  }
}

final videoSessionProvider = NotifierProvider<VideoSession, VideoSessionState>(VideoSession.new);

/// Lock-screen, notification, headphone and Bluetooth buttons while a video plays.
class _VideoButtons implements PlayerCommands {
  _VideoButtons(this._session);

  final VideoSession _session;

  @override
  Future<void> play() => _session.play();
  @override
  Future<void> pause() => _session.pause();
  @override
  Future<void> seek(Duration position) => _session.seek(position);
  @override
  Future<void> next() => _session.next();
  @override
  Future<void> previous() => _session.previous();
  @override
  Future<void> forward() => _session.skip(videoSkipStep);
  @override
  Future<void> rewind() => _session.skip(-videoSkipStep);
  @override
  Future<void> stop() => _session.pause(); // the video screen stays; closing it ends the session
}
