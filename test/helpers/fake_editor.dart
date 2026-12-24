// ignore_for_file: close_sinks
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/platform/ringtone_channel.dart';
import 'package:micbol_player/core/platform/save_work_channel.dart';
import 'package:micbol_player/core/platform/share_channel.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';

/// Waveforms without the phone: every file has the length in [lengths] (default 60 s) and flat peaks.
/// With [hold] the answer waits until [release] is called.
class FakeWaveformSource implements WaveformSource {
  FakeWaveformSource({this.lengths = const {}, this.failing = const {}, this.hold = false});

  final Map<String, Duration> lengths;

  /// uri → error code.
  final Map<String, String> failing;
  final bool hold;

  /// Zoomed stretches asked for.
  final List<(String, Duration, Duration)> parts = [];
  final List<String> asked = [];
  final List<Completer<void>> _waiting = [];
  int cancelled = 0;

  void release() {
    for (final c in _waiting) {
      if (!c.isCompleted) c.complete();
    }
    _waiting.clear();
  }

  @override
  WaveTask readPart(String uri, Duration from, Duration to) {
    parts.add((uri, from, to));
    return WaveTask(Future.value(WaveData(Float32List.fromList(List<double>.filled(1200, 0.25)), to - from)), () {});
  }

  @override
  WaveTask read(
    String uri, {
    Duration? knownLength,
    void Function(Duration length)? onLength,
    void Function(Float32List peaks)? onPeaks,
  }) {
    asked.add(uri);
    final gate = Completer<void>();
    if (hold) {
      _waiting.add(gate);
    } else {
      gate.complete();
    }
    final result = () async {
      final code = failing[uri];
      final length = lengths[uri] ?? knownLength ?? const Duration(seconds: 60);
      if (code == null) onLength?.call(length);
      await gate.future;
      if (code != null) throw WaveFailed(code);
      return WaveData(Float32List.fromList(List<double>.filled(200, 0.5)), length);
    }();
    return WaveTask(result, () => cancelled++);
  }
}

/// The preview player: remembers what it was asked; tests push positions / part ends.
class FakeEditorPlayer implements EditorPlayer {
  final StreamController<Duration> position = StreamController<Duration>.broadcast(sync: true);
  final StreamController<bool> playing = StreamController<bool>.broadcast(sync: true);
  final StreamController<void> ended = StreamController<void>.broadcast(sync: true);
  final StreamController<String> errors = StreamController<String>.broadcast(sync: true);

  /// (uri, start, end) of every part played.
  final List<(String, Duration, Duration)> parts = [];
  final List<String> calls = [];
  double gain = 1;
  bool disposed = false;

  @override
  Stream<Duration> get positionStream => position.stream;
  @override
  Stream<bool> get playingStream => playing.stream;
  @override
  Stream<void> get partEndedStream => ended.stream;
  @override
  Stream<String> get errorStream => errors.stream;

  @override
  Future<void> playPart(String uri, Duration start, Duration end) async => parts.add((uri, start, end));
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> seek(Duration position) async => calls.add('seek');
  @override
  Future<void> setGain(double gain) async => this.gain = gain;
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> dispose() async => disposed = true;
}

/// Saving without the phone: the test decides what happens through [events].
class FakeClipMaker implements ClipMaker {
  StreamController<MakeEvent> events = StreamController<MakeEvent>();
  List<ExportSpec>? lastParts;
  String? lastName;
  String? lastFolder;
  ExportQuality? lastQuality;
  int cancelled = 0;

  @override
  MakeTask make({
    required List<ExportSpec> parts,
    required String name,
    required ExportQuality quality,
    String? folder,
  }) {
    lastFolder = folder;
    lastParts = parts;
    lastName = name;
    lastQuality = quality;
    events = StreamController<MakeEvent>();
    return MakeTask(events.stream, () {
      cancelled++;
      if (events.isClosed) return;
      events
        ..add(const MakeFailed(MakeProblem.cancelled))
        ..close();
    });
  }
}

class FakeShare implements ShareChannel {
  FakeShare({this.result = ShareResult.opened});

  ShareResult result;
  final List<(String, bool)> shared = [];
  final List<String> texts = [];

  @override
  Future<ShareResult> share(String target, {String title = '', bool whatsapp = false}) async {
    shared.add((target, whatsapp));
    return result;
  }

  @override
  Future<ShareResult> shareText(String text) async {
    texts.add(text);
    return result;
  }
}

/// Records the "Saving…" notification calls: ('start', title) · ('progress', '45') · ('stop', result).
class FakeSaveWork implements SaveWorkChannel {
  final calls = <(String, String)>[];

  @override
  Future<void> start(String title, {bool voice = false, bool download = false, bool fetch = false}) async =>
      calls.add((voice ? 'startVoice' : (download ? 'startDownload' : (fetch ? 'startFetch' : 'start')), title));

  @override
  Future<void> progress(String title, int percent) async {
    titles.add(title);
    calls.add(('progress', '$percent'));
  }

  /// The notification title of each progress call.
  final titles = <String>[];

  @override
  Future<void> stop(String title, String result) async => calls.add(('stop', result));
}

List<Override> editorOverrides({
  required FakeWaveformSource waves,
  required FakeEditorPlayer player,
  FakeClipMaker? maker,
  FakeShare? share,
  FakeRingtone? ringtone,
  FakeSaveWork? work,
}) => [
  waveformSourceProvider.overrideWithValue(waves),
  editorPlayerFactoryProvider.overrideWithValue(() => player),
  clipMakerProvider.overrideWithValue(maker ?? FakeClipMaker()),
  shareProvider.overrideWithValue(share ?? FakeShare()),
  ringtoneProvider.overrideWithValue(ringtone ?? FakeRingtone()),
  saveWorkProvider.overrideWithValue(work ?? FakeSaveWork()),
];

/// "Modify system settings" starts off; [openSettings] switches it on (as if the person did it).
class FakeRingtone implements RingtoneChannel {
  bool allowed = false;
  bool allowWhenOpened = true;
  int opened = 0;
  final List<(String, RingtoneKind)> set_ = [];

  @override
  Future<bool> canWrite() async => allowed;

  @override
  Future<bool> openSettings() async {
    opened++;
    if (allowWhenOpened) allowed = true;
    return true;
  }

  @override
  Future<RingtoneResult> set(String uri, RingtoneKind kind) async {
    if (!allowed) return RingtoneResult.needsPermission;
    set_.add((uri, kind));
    return RingtoneResult.done;
  }
}

/// Pretend file picker: [next] is what the next pick returns (empty = backed out).
class FakeMediaPicker extends FilePickerChannel {
  FakeMediaPicker() : super(const MethodChannel('test/picker'));

  List<PickedMedia> next = const [];

  @override
  Future<List<PickedMedia>> pick({bool multiple = false}) async => next;
}
