// The pretend engine lives as long as each test; its streams are never closed on purpose.
// ignore_for_file: close_sinks

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/video_window_channel.dart';
import 'package:micbol_player/features/video/data/video_rules.dart';
import 'package:micbol_player/features/video/services/video_engine.dart';

/// A pretend video engine: remembers what it was asked; tests push events with emit…().
class FakeVideoEngine implements VideoEngine {
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _ended = StreamController<void>.broadcast();
  final _error = StreamController<String>.broadcast();
  final _tracks = StreamController<VideoTracks>.broadcast();
  final _size = StreamController<Size>.broadcast();

  final List<QueueItem> opened = [];
  final List<Duration?> openedStarts = [];
  final List<String> calls = [];
  Duration positionNow = Duration.zero;
  Duration durationNow = Duration.zero;
  bool isPlaying = false;
  bool stopped = false;
  double speed = 1;
  String subtitle = 'no';
  String audioTrack = 'auto';
  String? subtitleText;
  Duration subtitleDelay = Duration.zero;
  VideoFit? lastFit;
  double? lastSubtitleScale;

  void emitPosition(Duration d) {
    positionNow = d;
    _position.add(d);
  }

  void emitDuration(Duration d) {
    durationNow = d;
    _duration.add(d);
  }

  void emitPlaying(bool p) {
    isPlaying = p;
    _playing.add(p);
  }

  void emitEnded() => _ended.add(null);
  void emitError(String e) => _error.add(e);
  void emitTracks(VideoTracks t) => _tracks.add(t);
  void emitSize(Size s) => _size.add(s);

  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration> get durationStream => _duration.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<bool> get bufferingStream => _buffering.stream;
  @override
  Stream<void> get endedStream => _ended.stream;
  @override
  Stream<String> get errorStream => _error.stream;
  @override
  Stream<VideoTracks> get tracksStream => _tracks.stream;
  @override
  Stream<Size> get sizeStream => _size.stream;

  @override
  Duration get position => positionNow;
  @override
  Duration get duration => durationNow;

  @override
  Future<void> open(QueueItem item, {Duration? start, bool play = true}) async {
    opened.add(item);
    openedStarts.add(start);
    stopped = false;
    positionNow = start ?? Duration.zero;
    if (play) emitPlaying(true);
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
    calls.add('seek ${position.inSeconds}');
    positionNow = position;
  }

  @override
  Future<void> setSpeed(double s) async => speed = s;
  @override
  Future<void> setSubtitle(String id) async => subtitle = id;
  @override
  Future<void> setAudioTrack(String id) async => audioTrack = id;

  @override
  Future<void> addSubtitleText(String text, String title) async {
    subtitleText = text;
    subtitle = 'file';
  }

  @override
  Future<void> setSubtitleDelay(Duration delay) async => subtitleDelay = delay;

  @override
  Widget view({required VideoFit fit, required double subtitleScale}) {
    lastFit = fit;
    lastSubtitleScale = subtitleScale;
    return const ColoredBox(color: Color(0xFF222222), child: SizedBox.expand());
  }

  @override
  Future<void> stop() async {
    stopped = true;
    emitPlaying(false);
  }

  @override
  Future<void> dispose() async {}
}

/// Pretend Android window: brightness / volume / small window, all in memory.
class FakeVideoWindow implements VideoWindowChannel {
  FakeVideoWindow({this.pip = true});

  final bool pip;
  final _pipChanges = StreamController<bool>.broadcast();
  double? brightnessSet = 0.4;
  int volumeIndex = 5;
  int volumeMax = 15;
  bool autoPip = false;
  int pipEntered = 0;

  void emitPip(bool inPip) => _pipChanges.add(inPip);

  @override
  Future<double> brightness() async => brightnessSet ?? 0.5;
  @override
  Future<void> setBrightness(double? value) async => brightnessSet = value;
  @override
  Future<VolumeLevel> volume() async => VolumeLevel(volumeIndex, volumeMax);
  @override
  Future<void> setVolume(int index) async => volumeIndex = index;
  @override
  Future<bool> pipSupported() async => pip;
  final List<RotationMode> rotations = [];
  @override
  Future<void> setRotation(RotationMode mode) async => rotations.add(mode);

  bool keepScreenOn = false;

  @override
  Future<void> setKeepScreenOn({required bool on}) async => keepScreenOn = on;

  @override
  Future<bool> enterPip(int width, int height) async {
    if (!pip) return false;
    pipEntered++;
    return true;
  }

  @override
  Future<void> setAutoPip({required bool enabled, int width = 16, int height = 9}) async => autoPip = enabled;

  @override
  Stream<bool> get pipChanges => _pipChanges.stream;
}

/// Pretend picker for subtitle files. [next] is what the next pick returns (null = backed out);
/// [failWith] makes it throw instead.
class FakeSubtitlePicker extends FilePickerChannel {
  FakeSubtitlePicker() : super(const MethodChannel('test/picker'));

  PickedSubtitle? next;
  String? failWith;

  @override
  Future<PickedSubtitle?> pickSubtitle() async {
    final code = failWith;
    if (code != null) throw SubtitleReadError(code);
    return next;
  }
}

QueueItem clip(String title, {Duration length = const Duration(minutes: 3)}) =>
    QueueItem(uri: 'content://media/video/$title', title: title, durationMs: length.inMilliseconds, isVideo: true);
