import 'dart:async';

import 'package:media_kit/media_kit.dart';

import '../../../core/media/queue_item.dart';
import 'engine_settings.dart';

/// The sound engine as the player needs it. Behind an interface so the controller is tested with a fake.
///
/// The queue lives in Dart (PlayQueue). The engine only ever holds the current file and, for gapless playback,
/// the next one: media_kit opens a file handle for every content:// entry it is given, so handing it a whole
/// 2,000-song queue could run the phone out of file handles.
abstract interface class PlayerEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;

  /// The prepared next file started (gapless). The controller moves its queue on.
  Stream<void> get advancedStream;

  /// The current file finished and nothing was prepared after it.
  Stream<void> get endedStream;

  /// A file could not be played.
  Stream<String> get errorStream;

  Duration get position;
  Duration get duration;
  bool get isPlaying;

  /// Opens [item] (from [start]) and prepares [next] (from [nextStart]) for gapless playback.
  Future<void> load(QueueItem item, {Duration? start, QueueItem? next, Duration? nextStart, bool play = true});

  /// Changes the prepared next file (queue edited, shuffle, repeat).
  Future<void> setNext(QueueItem? next, {Duration? start});

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);

  /// 100 = normal, up to 200.
  Future<void> setVolumePercent(int percent);

  /// Repeat one: the same file loops.
  Future<void> setLoopOne(bool on);

  /// A–B repeat (both null = off).
  Future<void> setAbLoop(Duration? a, Duration? b);

  /// Stops and lets go of the file.
  Future<void> stop();

  Future<void> dispose();
}

/// The real engine: media_kit (libmpv), audio only.
class MediaKitEngine implements PlayerEngine {
  MediaKitEngine() : _player = Player(configuration: const PlayerConfiguration(title: 'MICBOL Player')) {
    _subs.add(_player.stream.playlist.listen(_onPlaylist));
    _subs.add(
      _player.stream.completed.listen((done) {
        if (done && !_hasNext && !_ended.isClosed) _ended.add(null);
      }),
    );
    _ready = _configure();
  }

  final Player _player;
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<void> _advanced = StreamController<void>.broadcast();
  final StreamController<void> _ended = StreamController<void>.broadcast();
  late final Future<void> _ready;

  /// True while a prepared next file sits at index 1.
  bool _hasNext = false;
  bool _advancing = false;

  Future<void> _configure() async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    // Audio only: album pictures inside MP3s are not decoded as video. Allows the 200 % boost.
    // Prefetch: the next file is opened early so there is no gap between songs.
    await native.setProperty('vid', 'no');
    await native.setProperty('volume-max', '200');
    await native.setProperty('prefetch-playlist', 'yes');
    await native.setProperty('gapless-audio', 'weak');
    await playFromFileOnly(native);
  }

  Future<void> _onPlaylist(Playlist playlist) async {
    // index 1 = the prepared next file is now playing → drop the finished one so it is index 0 again.
    if (!_hasNext || _advancing || playlist.index != 1 || playlist.medias.length < 2) return;
    _advancing = true;
    _hasNext = false;
    try {
      await _player.remove(0);
    } finally {
      _advancing = false;
    }
    if (!_advanced.isClosed) _advanced.add(null);
  }

  @override
  Stream<Duration> get positionStream => _player.stream.position;
  @override
  Stream<Duration> get durationStream => _player.stream.duration;
  @override
  Stream<bool> get playingStream => _player.stream.playing;
  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;
  @override
  Stream<void> get advancedStream => _advanced.stream;
  @override
  Stream<void> get endedStream => _ended.stream;
  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Duration get position => _player.state.position;
  @override
  Duration get duration => _player.state.duration;
  @override
  bool get isPlaying => _player.state.playing;

  @override
  Future<void> load(QueueItem item, {Duration? start, QueueItem? next, Duration? nextStart, bool play = true}) async {
    await _ready;
    // A–B points belong to one file.
    await setAbLoop(null, null);
    _hasNext = next != null;
    await _player.open(
      Playlist([Media(item.uri, start: start), if (next != null) Media(next.uri, start: nextStart)]),
      play: play,
    );
  }

  @override
  Future<void> setNext(QueueItem? next, {Duration? start}) async {
    await _ready;
    if (_advancing) return; // the controller calls again after the advance
    final count = _player.state.playlist.medias.length;
    if (_hasNext && count >= 2) await _player.remove(count - 1);
    _hasNext = false;
    if (next != null && count >= 1) {
      await _player.add(Media(next.uri, start: start));
      _hasNext = true;
    }
  }

  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setSpeed(double speed) => _player.setRate(speed);
  @override
  Future<void> setVolumePercent(int percent) => _player.setVolume(percent.clamp(0, 200).toDouble());

  @override
  Future<void> setLoopOne(bool on) => _player.setPlaylistMode(on ? PlaylistMode.single : PlaylistMode.none);

  @override
  Future<void> setAbLoop(Duration? a, Duration? b) async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    String seconds(Duration? d) => d == null ? 'no' : (d.inMilliseconds / 1000).toStringAsFixed(3);
    final on = a != null && b != null;
    await native.setProperty('ab-loop-a', on ? seconds(a) : 'no');
    await native.setProperty('ab-loop-b', on ? seconds(b) : 'no');
  }

  @override
  Future<void> stop() async {
    _hasNext = false;
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _advanced.close();
    await _ended.close();
    await _player.dispose();
  }
}
