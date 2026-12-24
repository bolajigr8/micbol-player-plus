import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../core/media/queue_item.dart';
import '../../player/services/engine_settings.dart';
import '../data/video_rules.dart';

/// One choosable track (subtitles or sound). [id] is the engine's own id; "no" = off.
class TrackChoice {
  const TrackChoice(this.id, this.label);

  final String id;
  final String label;

  @override
  bool operator ==(Object other) => other is TrackChoice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// What the video file offers. [subtitleId] / [audioId] = the chosen ones.
class VideoTracks {
  const VideoTracks({this.subtitles = const [], this.audio = const [], this.subtitleId = 'no', this.audioId = 'auto'});

  final List<TrackChoice> subtitles;
  final List<TrackChoice> audio;
  final String subtitleId;
  final String audioId;
}

/// The video engine as the video screen needs it. Behind an interface so the screen is tested with a fake.
abstract interface class VideoEngine {
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get bufferingStream;
  Stream<void> get endedStream;
  Stream<String> get errorStream;
  Stream<VideoTracks> get tracksStream;

  /// Picture size in pixels, when known.
  Stream<Size> get sizeStream;

  Duration get position;
  Duration get duration;

  Future<void> open(QueueItem item, {Duration? start, bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);
  Future<void> setSubtitle(String id);
  Future<void> setAudioTrack(String id);

  /// A subtitle file the person chose (its text). Shown at once.
  Future<void> addSubtitleText(String text, String title);

  /// Positive = subtitles later.
  Future<void> setSubtitleDelay(Duration delay);

  /// The picture (with subtitles), sized by [fit].
  Widget view({required VideoFit fit, required double subtitleScale});

  /// Lets go of the file (the video screen closed). The engine can open another one later.
  Future<void> stop();

  Future<void> dispose();
}

/// The real engine: media_kit with video on.
class MediaKitVideoEngine implements VideoEngine {
  MediaKitVideoEngine() : _player = Player(configuration: const PlayerConfiguration(title: 'MICBOL Player')) {
    _controller = VideoController(_player);
    final native = _player.platform;
    _ready = native is NativePlayer ? playFromFileOnly(native, megabytes: 32, secondsAhead: 10) : Future.value();
    _subs
      ..add(
        _player.stream.completed.listen((done) {
          if (done && !_ended.isClosed) _ended.add(null);
        }),
      )
      ..add(_player.stream.tracks.listen((_) => _emitTracks()))
      ..add(_player.stream.track.listen((_) => _emitTracks()))
      ..add(_player.stream.width.listen((_) => _emitSize()))
      ..add(_player.stream.height.listen((_) => _emitSize()));
  }

  final Player _player;
  late final VideoController _controller;
  late final Future<void> _ready;
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<void> _ended = StreamController<void>.broadcast();
  final StreamController<VideoTracks> _tracks = StreamController<VideoTracks>.broadcast();
  final StreamController<Size> _size = StreamController<Size>.broadcast();

  /// The engine's own track objects, by id (needed to choose one again).
  final Map<String, SubtitleTrack> _subtitleById = {};
  final Map<String, AudioTrack> _audioById = {};

  /// A chosen subtitle FILE: media_kit reports it as a data track; shown to the person as this id.
  static const String fileSubtitleId = 'file';
  String? _fileSubtitleTitle;

  @override
  Stream<Duration> get positionStream => _player.stream.position;
  @override
  Stream<Duration> get durationStream => _player.stream.duration;
  @override
  Stream<bool> get playingStream => _player.stream.playing;
  @override
  Stream<bool> get bufferingStream => _player.stream.buffering;
  @override
  Stream<void> get endedStream => _ended.stream;
  @override
  Stream<String> get errorStream => _player.stream.error;
  @override
  Stream<VideoTracks> get tracksStream => _tracks.stream;
  @override
  Stream<Size> get sizeStream => _size.stream;

  @override
  Duration get position => _player.state.position;
  @override
  Duration get duration => _player.state.duration;

  void _emitSize() {
    final w = _player.state.width ?? 0;
    final h = _player.state.height ?? 0;
    if (w > 0 && h > 0 && !_size.isClosed) _size.add(Size(w.toDouble(), h.toDouble()));
  }

  void _emitTracks() {
    if (_tracks.isClosed) return;
    final all = _player.state.tracks;
    final chosen = _player.state.track;
    _subtitleById.clear();
    _audioById.clear();
    final subtitles = <TrackChoice>[];
    var n = 0;
    for (final t in all.subtitle) {
      if (t.id == 'no' || t.id == 'auto' || t.data || t.uri) continue;
      n++;
      _subtitleById[t.id] = t;
      subtitles.add(TrackChoice(t.id, trackLabel(t.title, t.language, n)));
    }
    final fileTitle = _fileSubtitleTitle;
    if (fileTitle != null) subtitles.add(TrackChoice(fileSubtitleId, fileTitle));
    final audio = <TrackChoice>[];
    n = 0;
    for (final t in all.audio) {
      if (t.id == 'no' || t.id == 'auto' || t.uri) continue;
      n++;
      _audioById[t.id] = t;
      audio.add(TrackChoice(t.id, trackLabel(t.title, t.language, n)));
    }
    final sub = chosen.subtitle;
    _tracks.add(
      VideoTracks(
        subtitles: subtitles,
        audio: audio,
        subtitleId: sub.data ? fileSubtitleId : sub.id,
        audioId: chosen.audio.id,
      ),
    );
  }

  @override
  Future<void> open(QueueItem item, {Duration? start, bool play = true}) async {
    _fileSubtitleTitle = null;
    await _ready;
    await _player.open(Media(item.uri, start: start), play: play);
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
  Future<void> setSubtitle(String id) async {
    if (id == 'no') return _player.setSubtitleTrack(SubtitleTrack.no());
    final track = _subtitleById[id];
    if (track != null) await _player.setSubtitleTrack(track);
  }

  @override
  Future<void> setAudioTrack(String id) async {
    final track = _audioById[id];
    if (track != null) await _player.setAudioTrack(track);
  }

  @override
  Future<void> addSubtitleText(String text, String title) async {
    _fileSubtitleTitle = title;
    await _player.setSubtitleTrack(SubtitleTrack.data(text, title: title));
    _emitTracks();
  }

  @override
  Future<void> setSubtitleDelay(Duration delay) async {
    final native = _player.platform;
    if (native is NativePlayer) {
      await native.setProperty('sub-delay', (delay.inMilliseconds / 1000).toStringAsFixed(3));
    }
  }

  @override
  Widget view({required VideoFit fit, required double subtitleScale}) => Video(
    controller: _controller,
    controls: null, // our own controls (media_kit's NoVideoControls is just null)
    fit: fit == VideoFit.fill ? BoxFit.cover : (fit == VideoFit.fit ? BoxFit.contain : BoxFit.fill),
    aspectRatio: fit.aspectRatio,
    // (media_kit pauses by itself when the app is closed or hidden, also when the small window is closed with its X.)
    subtitleViewConfiguration: SubtitleViewConfiguration(
      // media_kit shrinks subtitles for screens smaller than a TV; a fixed, readable size instead.
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        height: 1.3,
        fontSize: 18 * subtitleScale,
        color: Colors.white,
        backgroundColor: const Color(0xAA000000),
      ),
    ),
  );

  @override
  Future<void> stop() async {
    _fileSubtitleTitle = null;
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _ended.close();
    await _tracks.close();
    await _size.close();
    await _player.dispose();
  }
}
