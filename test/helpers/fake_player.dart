// The pretend engine and focus live as long as each test; their streams are never closed on purpose.
// ignore_for_file: close_sinks

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/features/player/providers/player_controller.dart';
import 'package:micbol_player/features/player/services/audio_focus.dart';
import 'package:micbol_player/features/player/services/player_engine.dart';
import 'package:micbol_player/features/video/providers/video_session.dart';

import 'fake_video.dart';

/// Pretend sound engine: remembers what it was told; tests push events with the `emit…` helpers.
class FakeEngine implements PlayerEngine {
  final List<String> calls = [];
  QueueItem? loaded;
  QueueItem? prepared;
  Duration? loadedStart;
  Duration? preparedStart;
  double speed = 1;
  int volume = 100;
  bool loopOne = false;
  (Duration?, Duration?) ab = (null, null);

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;

  final _positionC = StreamController<Duration>.broadcast();
  final _durationC = StreamController<Duration>.broadcast();
  final _playingC = StreamController<bool>.broadcast();
  final _bufferingC = StreamController<bool>.broadcast();
  final _advancedC = StreamController<void>.broadcast();
  final _endedC = StreamController<void>.broadcast();
  final _errorC = StreamController<String>.broadcast();

  void emitPosition(Duration p) {
    _position = p;
    _positionC.add(p);
  }

  void emitDuration(Duration d) {
    _duration = d;
    _durationC.add(d);
  }

  void emitPlaying(bool playing) {
    _playing = playing;
    _playingC.add(playing);
  }

  /// The prepared song started by itself (gapless).
  void emitAdvanced() {
    loaded = prepared;
    prepared = null;
    _position = Duration.zero;
    _advancedC.add(null);
  }

  void emitEnded() {
    _playing = false;
    _playingC.add(false);
    _endedC.add(null);
  }

  void emitError(String text) => _errorC.add(text);

  @override
  Stream<Duration> get positionStream => _positionC.stream;
  @override
  Stream<Duration> get durationStream => _durationC.stream;
  @override
  Stream<bool> get playingStream => _playingC.stream;
  @override
  Stream<bool> get bufferingStream => _bufferingC.stream;
  @override
  Stream<void> get advancedStream => _advancedC.stream;
  @override
  Stream<void> get endedStream => _endedC.stream;
  @override
  Stream<String> get errorStream => _errorC.stream;

  @override
  Duration get position => _position;
  @override
  Duration get duration => _duration;
  @override
  bool get isPlaying => _playing;

  @override
  Future<void> load(QueueItem item, {Duration? start, QueueItem? next, Duration? nextStart, bool play = true}) async {
    calls.add('load:${item.title}');
    loaded = item;
    loadedStart = start;
    prepared = next;
    preparedStart = nextStart;
    _position = start ?? Duration.zero;
    ab = (null, null);
    if (play) emitPlaying(true);
  }

  @override
  Future<void> setNext(QueueItem? next, {Duration? start}) async {
    prepared = next;
    preparedStart = start;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    emitPlaying(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emitPlaying(false);
  }

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inSeconds}');
    _position = position;
  }

  @override
  Future<void> setSpeed(double s) async => speed = s;
  @override
  Future<void> setVolumePercent(int percent) async => volume = percent;
  @override
  Future<void> setLoopOne(bool on) async => loopOne = on;
  @override
  Future<void> setAbLoop(Duration? a, Duration? b) async => ab = (a, b);

  @override
  Future<void> stop() async {
    calls.add('stop');
    loaded = null;
    prepared = null;
    emitPlaying(false);
  }

  @override
  Future<void> dispose() async {}
}

class FakeFocus implements AudioFocus {
  bool allow = true;
  bool active = false;
  final StreamController<FocusEvent> controller = StreamController<FocusEvent>.broadcast();

  @override
  Future<bool> activate() async => active = allow;
  @override
  Future<void> deactivate() async => active = false;
  @override
  Stream<FocusEvent> get events => controller.stream;
}

class FakeNotificationAsker implements NotificationAsker {
  int asked = 0;
  @override
  Future<void> askOnce() async => asked++;
}

/// Music + video players with pretend engines (no test ever starts the real media engine).
List<Override> playerOverrides({
  required FakeEngine engine,
  FakeFocus? focus,
  FakeNotificationAsker? asker,
  FakeVideoEngine? video,
  FakeVideoWindow? window,
}) => [
  playerEngineProvider.overrideWithValue(engine),
  audioFocusProvider.overrideWithValue(focus ?? FakeFocus()),
  notificationAskerProvider.overrideWithValue(asker ?? FakeNotificationAsker()),
  videoEngineProvider.overrideWithValue(video ?? FakeVideoEngine()),
  videoWindowProvider.overrideWithValue(window ?? FakeVideoWindow()),
];

QueueItem song(String title, {Duration length = const Duration(minutes: 4)}) =>
    QueueItem(uri: 'content://media/$title', title: title, durationMs: length.inMilliseconds);
