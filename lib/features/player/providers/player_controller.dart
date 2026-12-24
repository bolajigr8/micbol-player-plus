import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/storage_service.dart';
import '../data/error_gate.dart';
import '../data/play_queue.dart';
import '../data/player_rules.dart';
import '../services/audio_focus.dart';
import '../services/audio_handler.dart';
import '../services/player_engine.dart';
import 'last_session.dart';

// ---- Building blocks (fakes in tests) ---------------------------------------------------------------------------

final playerEngineProvider = Provider<PlayerEngine>((ref) {
  final engine = MediaKitEngine();
  ref.onDispose(() => unawaited(engine.dispose()));
  return engine;
});

final audioFocusProvider = Provider<AudioFocus>((_) => PhoneAudioFocus());

final notificationAskerProvider = Provider<NotificationAsker>(
  (ref) => PhoneNotificationAsker(ref.watch(storageServiceProvider)),
);

/// The media-session bridge; set in bootstrap() once audio_service started. Null = no notification (tests, or
/// the service could not start) — playing still works.
final audioHandlerProvider = Provider<MicbolAudioHandler?>((_) => null);

/// Where the song is now (updates many times a second — only widgets that show time listen to it).
final playerPositionProvider = StreamProvider<Duration>((ref) => ref.watch(playerEngineProvider).positionStream);

// ---- State -------------------------------------------------------------------------------------------------------

@immutable
class PlayerState {
  const PlayerState({
    this.queue,
    this.playing = false,
    this.buffering = false,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.boost = 100,
    this.repeat = PlayRepeat.off,
    this.shuffle = false,
    this.ab = const AbLoop(),
    this.sleep,
    this.finished = false,
    this.errorCount = 0,
  });

  /// Null = nothing loaded (no mini player).
  final PlayQueue? queue;
  final bool playing;
  final bool buffering;
  final Duration duration;
  final double speed;
  final int boost;
  final PlayRepeat repeat;
  final bool shuffle;
  final AbLoop ab;
  final SleepTimer? sleep;

  /// The last song ended and nothing follows (play starts it again).
  final bool finished;

  /// Goes up each time a file could not be played (the screen shows a short message).
  final int errorCount;

  QueueItem? get current => queue?.current;

  PlayerState copyWith({
    PlayQueue? queue,
    bool clearQueue = false,
    bool? playing,
    bool? buffering,
    Duration? duration,
    double? speed,
    int? boost,
    PlayRepeat? repeat,
    bool? shuffle,
    AbLoop? ab,
    SleepTimer? sleep,
    bool clearSleep = false,
    bool? finished,
    int? errorCount,
  }) => PlayerState(
    queue: clearQueue ? null : (queue ?? this.queue),
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    duration: duration ?? this.duration,
    speed: speed ?? this.speed,
    boost: boost ?? this.boost,
    repeat: repeat ?? this.repeat,
    shuffle: shuffle ?? this.shuffle,
    ab: ab ?? this.ab,
    sleep: clearSleep ? null : (sleep ?? this.sleep),
    finished: finished ?? this.finished,
    errorCount: errorCount ?? this.errorCount,
  );
}

// ---- Controller --------------------------------------------------------------------------------------------------

/// Everything the player does. Screens and the notification only call these methods.
class PlayerController extends Notifier<PlayerState> implements PlayerCommands {
  static const Duration _saveEvery = Duration(seconds: 5);

  PlayerEngine get _engine => ref.read(playerEngineProvider);
  AppDatabase get _db => ref.read(appDatabaseProvider);
  StorageService get _storage => ref.read(storageServiceProvider);
  MicbolAudioHandler? get _handler => ref.read(audioHandlerProvider);

  Timer? _sleepTimer;
  DateTime _lastSaved = DateTime.fromMillisecondsSinceEpoch(0);
  bool _pausedByFocus = false;

  LastSessionStore get _last => ref.read(lastSessionProvider.notifier);

  /// One-time start point for the next [_loadCurrent] (see [playItems]).
  Duration? _startAt;
  bool _ducked = false;

  /// Each load gets a number; a slow load that was overtaken by a newer one does nothing afterwards.
  int _loadTicket = 0;

  /// Errors are told only when the song doesn't play on (see ErrorGate), once per song.
  late final ErrorGate _errors = ErrorGate(() {
    if (ref.mounted) state = state.copyWith(errorCount: state.errorCount + 1);
  });

  @override
  PlayerState build() {
    final engine = ref.watch(playerEngineProvider);
    final focus = ref.watch(audioFocusProvider);
    final subs = <StreamSubscription<Object?>>[
      engine.playingStream.listen((playing) {
        if (playing == state.playing) return;
        state = state.copyWith(playing: playing, finished: playing ? false : null);
        _publish();
        if (!playing) unawaited(_saveResume(force: true));
      }),
      engine.bufferingStream.listen((buffering) {
        state = state.copyWith(buffering: buffering);
        _publish();
      }),
      engine.durationStream.listen((duration) {
        if (duration <= Duration.zero || duration == state.duration) return;
        state = state.copyWith(duration: duration);
        _publish();
      }),
      engine.positionStream.listen(_onPosition),
      engine.advancedStream.listen((_) => unawaited(_onAdvanced())),
      engine.endedStream.listen((_) => unawaited(_onEnded())),
      engine.errorStream.listen((_) => _errors.error(engine.position)),
      focus.events.listen((e) => unawaited(_onFocus(e))),
    ];
    ref.onDispose(() {
      for (final s in subs) {
        unawaited(s.cancel());
      }
      _sleepTimer?.cancel();
      _errors.dispose();
    });
    _handler?.commands = this;

    final storage = ref.read(storageServiceProvider);
    final speed = storage.getDouble(StorageKey.playerSpeed) ?? 1.0;
    final boost = storage.getInt(StorageKey.playerBoost) ?? 100;
    return PlayerState(
      speed: playbackSpeeds.contains(speed) ? speed : 1.0,
      boost: boostLevels.contains(boost) ? boost : 100,
      repeat: PlayRepeat.values.asNameMap()[storage.getString(StorageKey.playerRepeat)] ?? PlayRepeat.off,
      shuffle: storage.getBool(StorageKey.playerShuffle) ?? false,
    );
  }

  // ---- Start playing ---------------------------------------------------------------------------------------

  /// Plays [items] starting at [index] (the list the song was tapped in becomes the queue).
  /// [startAt]: where the first one starts (video → "Play as audio"); otherwise its saved point, if any.
  Future<void> playItems(List<QueueItem> items, int index, {Duration? startAt}) async {
    if (items.isEmpty) return;
    await _saveResume(force: true);
    _startAt = startAt;
    unawaited(ref.read(notificationAskerProvider).askOnce());
    final queue = PlayQueue.start(items, index, shuffle: state.shuffle, repeat: state.repeat);
    state = state.copyWith(queue: queue, duration: queue.current.duration ?? Duration.zero, ab: const AbLoop());
    await _loadCurrent(play: true);
  }

  /// Opens a "Continue listening" item at its saved point.
  Future<void> resumeItem(QueueItem item) => playItems([item], 0);

  Future<void> _loadCurrent({required bool play}) async {
    final queue = state.queue;
    if (queue == null) return;
    final ticket = ++_loadTicket;
    _errors.newItem();
    // Taken now (before any wait), so a load that gets replaced can't leave it behind for another song.
    final startAt = _startAt;
    _startAt = null;
    final item = queue.current;
    _last.opened(queue.items, queue.items.indexOf(item), video: false);
    final next = queue.preloadItem;
    final starts = await _db.resumePositions([item.uri, ?next?.uri]);
    if (ticket != _loadTicket) return;
    final start = startAt ?? ResumeRules.startFrom(starts[item.uri], item.duration);
    final nextStart = next == null ? null : ResumeRules.startFrom(starts[next.uri], next.duration);
    if (play) await _activateFocus();
    state = state.copyWith(finished: false, ab: const AbLoop(), duration: item.duration ?? Duration.zero);
    await _engine.load(item, start: start, next: next, nextStart: nextStart, play: play);
    await _engine.setSpeed(state.speed);
    await _engine.setVolumePercent(_volume);
    await _engine.setLoopOne(state.repeat == PlayRepeat.one);
    _publish();
  }

  /// Gets the following song ready again after the queue, shuffle or repeat changed.
  Future<void> _refreshNext() async {
    final queue = state.queue;
    if (queue == null) return;
    final next = queue.preloadItem;
    Duration? start;
    if (next != null) {
      final saved = await _db.resumePositions([next.uri]);
      start = ResumeRules.startFrom(saved[next.uri], next.duration);
    }
    await _engine.setNext(next, start: start);
  }

  // ---- Engine events ---------------------------------------------------------------------------------------

  Future<void> _onAdvanced() async {
    final queue = state.queue;
    final nextPos = queue?.autoNextPos;
    if (queue == null || nextPos == null) return;
    await _finishItem(queue.current);
    _errors.newItem();
    final moved = queue.moveTo(nextPos);
    // The engine may already have told the new length (before this event) — don't wipe it.
    final length = moved.current.duration ?? _engine.duration;
    state = state.copyWith(queue: moved, ab: const AbLoop(), duration: length);
    _last.opened(moved.items, moved.items.indexOf(moved.current), video: false);
    _publish();
    if (state.sleep?.endOfItem ?? false) {
      // "End of this song" passed while the next one had already started: stop at its very beginning.
      await _sleepNow();
      await _engine.seek(Duration.zero);
    }
    await _refreshNext();
  }

  Future<void> _onEnded() async {
    final queue = state.queue;
    if (queue == null) return;
    await _finishItem(queue.current);
    if (state.sleep?.endOfItem ?? false) {
      await _sleepNow();
      state = state.copyWith(finished: true);
      return;
    }
    final nextPos = queue.autoNextPos;
    if (nextPos != null) {
      // The next song was not prepared in time: open it now.
      state = state.copyWith(queue: queue.moveTo(nextPos));
      await _loadCurrent(play: true);
      return;
    }
    state = state.copyWith(finished: true, playing: false);
    _last.clear();
    _publish();
  }

  void _onPosition(Duration position) {
    _errors.position(position);
    final now = DateTime.now();
    if (now.difference(_lastSaved) >= _saveEvery) unawaited(_saveResume());
    // "End of this song": pause just before it ends (the next song is prepared and would start by itself).
    final sleep = state.sleep;
    if (sleep != null && sleep.endOfItem && state.playing) {
      final length = state.duration;
      if (length > Duration.zero && length - position <= const Duration(milliseconds: 400)) {
        unawaited(_sleepNow());
      }
    }
  }

  Future<void> _onFocus(FocusEvent event) async {
    switch (event) {
      case FocusEvent.pause:
        if (state.playing) {
          _pausedByFocus = true;
          await _engine.pause();
        }
      case FocusEvent.resume:
        if (_pausedByFocus) {
          _pausedByFocus = false;
          await play();
        }
      case FocusEvent.duck:
        _ducked = true;
        await _engine.setVolumePercent(_volume);
      case FocusEvent.unduck:
        _ducked = false;
        await _engine.setVolumePercent(_volume);
      case FocusEvent.noisy:
        _pausedByFocus = false;
        await _engine.pause();
    }
  }

  int get _volume => _ducked ? (state.boost * 0.3).round() : state.boost;

  // ---- Controls (also used by the notification) -------------------------------------------------------------

  @override
  Future<void> play() async {
    if (state.queue == null) return;
    _pausedByFocus = false;
    if (!await _activateFocus()) return;
    if (state.finished) {
      state = state.copyWith(finished: false);
      await _engine.seek(Duration.zero);
    }
    await _engine.play();
  }

  @override
  Future<void> pause() async {
    _pausedByFocus = false;
    await _engine.pause();
  }

  Future<void> togglePlay() => state.playing ? pause() : play();

  @override
  Future<void> seek(Duration position) async {
    final length = state.duration;
    var target = position.isNegative ? Duration.zero : position;
    if (length > Duration.zero && target > length) target = length;
    await _engine.seek(target);
    if (state.finished && target < length) state = state.copyWith(finished: false);
    _publish(position: target);
  }

  @override
  Future<void> forward() => seek(_engine.position + forwardStep);

  @override
  Future<void> rewind() => seek(_engine.position - rewindStep);

  @override
  Future<void> next() async {
    final queue = state.queue;
    final pos = queue?.skipNextPos;
    if (queue == null || pos == null) return;
    await _saveResume(force: true);
    state = state.copyWith(queue: queue.moveTo(pos));
    await _loadCurrent(play: true);
  }

  @override
  Future<void> previous() async {
    final queue = state.queue;
    if (queue == null) return;
    if (_engine.position > previousRestartsAfter || queue.length == 1) {
      await seek(Duration.zero);
      return;
    }
    await _saveResume(force: true);
    state = state.copyWith(queue: queue.moveTo(queue.skipPreviousPos));
    await _loadCurrent(play: true);
  }

  /// Tap a song in the queue list.
  Future<void> jumpTo(int index) async {
    final queue = state.queue;
    if (queue == null || index < 0 || index >= queue.length) return;
    await _saveResume(force: true);
    state = state.copyWith(queue: queue.moveTo(index));
    await _loadCurrent(play: true);
  }

  /// × on the mini player: closed on purpose, so nothing is offered to continue.
  Future<void> close() async {
    await stop();
    _last.clear();
  }

  /// Stop (the notification's button, or the app swiped away while paused): the app offers to continue later.
  @override
  Future<void> stop() async {
    await _saveResume(force: true);
    _loadTicket++;
    _sleepTimer?.cancel();
    await _engine.stop();
    _last.refresh();
    state = state.copyWith(clearQueue: true, playing: false, clearSleep: true, ab: const AbLoop(), finished: false);
    _publish();
    await ref.read(audioFocusProvider).deactivate();
  }

  // ---- Settings of the player --------------------------------------------------------------------------------

  Future<void> setSpeed(double speed) async {
    state = state.copyWith(speed: speed);
    await _engine.setSpeed(speed);
    _publish();
    await _storage.setDouble(StorageKey.playerSpeed, speed);
  }

  Future<void> setBoost(int percent) async {
    state = state.copyWith(boost: percent);
    await _engine.setVolumePercent(_volume);
    await _storage.setInt(StorageKey.playerBoost, percent);
  }

  /// off → all → one → off.
  Future<void> cycleRepeat() async {
    final mode = PlayRepeat.values[(state.repeat.index + 1) % PlayRepeat.values.length];
    state = state.copyWith(repeat: mode, queue: state.queue?.withRepeat(mode));
    await _engine.setLoopOne(mode == PlayRepeat.one);
    await _refreshNext();
    await _storage.setString(StorageKey.playerRepeat, mode.name);
  }

  Future<void> toggleShuffle() async {
    final on = !state.shuffle;
    state = state.copyWith(shuffle: on, queue: state.queue?.withShuffle(on));
    await _refreshNext();
    await _storage.setBool(StorageKey.playerShuffle, on);
  }

  /// A–B repeat button: 1st tap = A, 2nd = B (loop starts), 3rd = off.
  Future<void> tapAb() async {
    final ab = state.ab.tap(_engine.position);
    state = state.copyWith(ab: ab);
    await _engine.setAbLoop(ab.isActive ? ab.a : null, ab.isActive ? ab.b : null);
  }

  Future<void> clearAb() async {
    state = state.copyWith(ab: const AbLoop());
    await _engine.setAbLoop(null, null);
  }

  // ---- Queue editing -----------------------------------------------------------------------------------------

  Future<void> playNext(List<QueueItem> items) async {
    final queue = state.queue;
    if (queue == null) return playItems(items, 0);
    state = state.copyWith(queue: queue.insertNext(items));
    await _refreshNext();
  }

  Future<void> addToQueue(List<QueueItem> items) async {
    final queue = state.queue;
    if (queue == null) return playItems(items, 0);
    state = state.copyWith(queue: queue.append(items));
    await _refreshNext();
  }

  Future<void> removeFromQueue(int index) async {
    final queue = state.queue;
    if (queue == null) return;
    final updated = queue.removeAt(index);
    if (updated == null) return stop();
    final currentGone = index == queue.pos;
    state = state.copyWith(queue: updated);
    if (currentGone) {
      await _loadCurrent(play: state.playing);
    } else {
      await _refreshNext();
    }
  }

  Future<void> moveInQueue(int from, int to) async {
    final queue = state.queue;
    if (queue == null) return;
    state = state.copyWith(queue: queue.move(from, to));
    await _refreshNext();
  }

  // ---- Sleep timer -------------------------------------------------------------------------------------------

  void setSleepTimer(Duration duration) {
    _sleepTimer?.cancel();
    _sleepTimer = Timer(duration, () => unawaited(_sleepNow()));
    state = state.copyWith(sleep: SleepTimer.after(duration, DateTime.now()));
  }

  void setSleepAtEndOfItem() {
    _sleepTimer?.cancel();
    state = state.copyWith(sleep: const SleepTimer.endOfItem());
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    state = state.copyWith(clearSleep: true);
  }

  Future<void> _sleepNow() async {
    _sleepTimer?.cancel();
    state = state.copyWith(clearSleep: true);
    await pause();
  }

  // ---- Bookmarks ---------------------------------------------------------------------------------------------

  /// Marks the current moment. Returns the bookmark id (to add a note).
  Future<int?> addBookmark({String note = ''}) async {
    final item = state.current;
    if (item == null) return null;
    return _db.addBookmark(item, _engine.position, note: note);
  }

  /// The bookmark close to the playing moment (see [bookmarkNear]), or null.
  Future<int?> bookmarkNearNow() async {
    final item = state.current;
    if (item == null) return null;
    return bookmarkNearby(await _db.bookmarkPlaces(item.uri), _engine.position);
  }

  // ---- Helpers -----------------------------------------------------------------------------------------------

  Future<bool> _activateFocus() async {
    try {
      return await ref.read(audioFocusProvider).activate();
    } on Exception {
      return true; // play anyway
    }
  }

  /// Saves (or clears) the "continue where I stopped" point of the current long file.
  Future<void> _saveResume({bool force = false}) async {
    final item = state.current;
    if (item == null) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSaved) < _saveEvery) return;
    _lastSaved = now;
    final length = state.duration > Duration.zero ? state.duration : (item.duration ?? Duration.zero);
    final position = _engine.position;
    if (!state.finished) _last.place(item, position, length);
    if (!ResumeRules.tracks(length)) return;
    if (ResumeRules.shouldSave(position, length)) {
      await _db.saveResumePoint(item.copyWith(durationMs: length.inMilliseconds), position, length);
    } else if (ResumeRules.isFinished(position, length)) {
      await _db.clearResumePoint(item.uri);
    }
  }

  /// A file played to the end: forget its resume point.
  Future<void> _finishItem(QueueItem item) async {
    final length = state.duration > Duration.zero ? state.duration : item.duration;
    if (ResumeRules.tracks(length)) await _db.clearResumePoint(item.uri);
  }

  /// The video screen closed: the notification shows the music player again (paused song, or nothing).
  void takeBackSession() {
    final handler = _handler;
    if (handler == null) return;
    handler
      ..videoOwnsSession = false
      ..commands = this;
    _publish();
  }

  void _publish({Duration? position}) {
    if (_handler?.videoOwnsSession ?? false) return;
    _show(position: position);
  }

  void _show({Duration? position}) => _handler?.show(
    item: state.current,
    playing: state.playing,
    buffering: state.buffering,
    position: position ?? _engine.position,
    duration: state.duration,
    speed: state.speed,
  );
}

final playerControllerProvider = NotifierProvider<PlayerController, PlayerState>(PlayerController.new);
