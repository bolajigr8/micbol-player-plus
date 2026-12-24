import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/platform/audio_export_channel.dart';
import '../../../core/platform/media_job.dart';
import '../../../core/platform/media_saver_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/waveform_channel.dart';
import '../../player/services/engine_settings.dart';
import '../logic/edit_list.dart';
import '../logic/wave_bars.dart';

// The editor's helpers (S5), each behind a small interface so the editor is tested with fakes.

// ---- Waveform -------------------------------------------------------------------------------------------------

/// A file's waveform: loudest value (0..1) per block, and the file's real length.
class WaveData {
  const WaveData(this.peaks, this.duration);

  final Float32List peaks;
  final Duration duration;
}

/// Reading one file's waveform; [cancel] stops it (the future then fails with [WaveCancelled]).
class WaveTask {
  WaveTask(this.result, this.cancel);

  final Future<WaveData> result;
  final void Function() cancel;
}

class WaveCancelled implements Exception {
  const WaveCancelled();
}

/// The file couldn't be read ([code] from the phone, e.g. "no_audio").
class WaveFailed implements Exception {
  const WaveFailed(this.code);

  final String code;
}

abstract interface class WaveformSource {
  /// The whole file. [knownLength] comes from the library, null = unknown. [onLength] is called as soon as the file
  /// is open (well under a second), [onPeaks] with the picture so far, rough first: the editor doesn't wait for the end.
  WaveTask read(
    String uri, {
    Duration? knownLength,
    void Function(Duration length)? onLength,
    void Function(Float32List peaks)? onPeaks,
  });

  /// Only [from]–[to], in fine detail (zoomed in). Not remembered.
  WaveTask readPart(String uri, Duration from, Duration to);
}

/// The real one: WaveformReader.kt, remembered on disk so a file opens instantly the next time.
/// Cache: `<app cache>/waves/<key>.peaks` = 8 bytes length (ms) + float32 peaks. At most [maxFiles] files.
class NativeWaveformSource implements WaveformSource {
  NativeWaveformSource(this._channel, {Future<Directory> Function()? cacheRoot, this.maxFiles = 60})
    : _cacheRoot = cacheRoot ?? getApplicationCacheDirectory;

  final WaveformChannel _channel;
  final Future<Directory> Function() _cacheRoot;
  final int maxFiles;

  @override
  WaveTask read(
    String uri, {
    Duration? knownLength,
    void Function(Duration length)? onLength,
    void Function(Float32List peaks)? onPeaks,
  }) {
    var cancelled = false;
    String? jobId;
    final result = () async {
      final file = await _cacheFile(uri, knownLength);
      final cached = await _readCache(file);
      if (cached != null) return cached;
      if (cancelled) throw const WaveCancelled();
      final job = _channel.read(uri: uri, buckets: bucketsFor(knownLength ?? const Duration(minutes: 10)));
      jobId = job.jobId;
      await for (final e in job.events) {
        switch (e.type) {
          case JobEventType.progress:
            final length = WaveformChannel.lengthOf(e);
            if (length != null) onLength?.call(length);
            if (e.data['peaks'] != null) onPeaks?.call(WaveformChannel.peaksOf(e));
          case JobEventType.done:
            final peaks = WaveformChannel.peaksOf(e);
            final ms = (e.data['durationMs'] as num?)?.toInt() ?? knownLength?.inMilliseconds ?? 0;
            final data = WaveData(peaks, Duration(milliseconds: ms));
            unawaited(_writeCache(file, data));
            return data;
          case JobEventType.cancelled:
            throw const WaveCancelled();
          case JobEventType.error:
            throw WaveFailed(e.errorCode);
        }
      }
      throw const WaveFailed('no_answer');
    }();
    return WaveTask(result, () {
      cancelled = true;
      final id = jobId;
      if (id != null) unawaited(_channel.cancel(id).catchError((Object _) {}));
    });
  }

  @override
  WaveTask readPart(String uri, Duration from, Duration to) {
    final job = _channel.read(uri: uri, buckets: detailBuckets, start: from, end: to);
    final result = () async {
      await for (final e in job.events) {
        switch (e.type) {
          case JobEventType.progress:
            break;
          case JobEventType.done:
            return WaveData(WaveformChannel.peaksOf(e), to - from);
          case JobEventType.cancelled:
            throw const WaveCancelled();
          case JobEventType.error:
            throw WaveFailed(e.errorCode);
        }
      }
      throw const WaveFailed('no_answer');
    }();
    return WaveTask(result, () => unawaited(_channel.cancel(job.jobId).catchError((Object _) {})));
  }

  Future<File> _cacheFile(String uri, Duration? length) async {
    final dir = Directory(p.join((await _cacheRoot()).path, 'waves'));
    return File(p.join(dir.path, '${stableKey('$uri|${length?.inMilliseconds ?? 0}')}.peaks'));
  }

  static Future<WaveData?> _readCache(File file) async {
    try {
      if (!file.existsSync()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.length < 12 || (bytes.length - 8) % 4 != 0) return null;
      final view = ByteData.sublistView(bytes);
      final ms = view.getInt64(0, Endian.little);
      final peaks = Float32List((bytes.length - 8) ~/ 4);
      for (var i = 0; i < peaks.length; i++) {
        peaks[i] = view.getFloat32(8 + i * 4, Endian.little);
      }
      unawaited(file.setLastModified(DateTime.now()).catchError((Object _) {}));
      return WaveData(peaks, Duration(milliseconds: ms));
    } on Object {
      return null; // a damaged cache file is simply read again from the media file
    }
  }

  Future<void> _writeCache(File file, WaveData data) async {
    try {
      await file.parent.create(recursive: true);
      final bytes = ByteData(8 + data.peaks.length * 4)..setInt64(0, data.duration.inMilliseconds, Endian.little);
      for (var i = 0; i < data.peaks.length; i++) {
        bytes.setFloat32(8 + i * 4, data.peaks[i], Endian.little);
      }
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      // Keep the cache small: forget the oldest files.
      final files = file.parent.listSync().whereType<File>().toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      for (final old in files.skip(maxFiles)) {
        old.deleteSync();
      }
    } on Object {
      // The cache is only a speed-up; never fail the editor for it.
    }
  }
}

/// A short name that is always the same for the same text (FNV-1a, 2 × 32 bit), for cache file names.
String stableKey(String text) {
  var a = 0x811c9dc5;
  var b = 0x01000193 ^ 0x5bd1e995;
  for (final unit in text.codeUnits) {
    a = ((a ^ unit) * 0x01000193) & 0xffffffff;
    b = ((b ^ unit) * 0x01000193 + 7) & 0xffffffff;
  }
  return '${a.toRadixString(16).padLeft(8, '0')}${b.toRadixString(16).padLeft(8, '0')}';
}

// ---- Preview player ---------------------------------------------------------------------------------------------

/// Plays one part of one file at a time for the editor's preview (its own player; the music player is paused).
abstract interface class EditorPlayer {
  /// Time inside the file being played.
  Stream<Duration> get positionStream;
  Stream<bool> get playingStream;

  /// The part given to [playPart] finished.
  Stream<void> get partEndedStream;
  Stream<String> get errorStream;

  /// Plays [uri] from [start] and stops by itself at [end].
  Future<void> playPart(String uri, Duration start, Duration end);
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration position);

  /// 1.0 = normal, up to 2.0 (the edit's volume, so the preview sounds like the result).
  Future<void> setGain(double gain);
  Future<void> stop();
  Future<void> dispose();
}

/// The real one: media_kit; `end` makes mpv stop exactly at the end of the part.
class MediaKitEditorPlayer implements EditorPlayer {
  MediaKitEditorPlayer() : _player = Player(configuration: const PlayerConfiguration(title: 'MICBOL Player')) {
    _subs.add(
      _player.stream.completed.listen((done) {
        if (done && !_ended.isClosed) _ended.add(null);
      }),
    );
    _ready = _configure();
  }

  final Player _player;
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<void> _ended = StreamController<void>.broadcast();
  late final Future<void> _ready;

  Future<void> _configure() async {
    final native = _player.platform;
    if (native is! NativePlayer) return;
    await native.setProperty('vid', 'no'); // only the sound, also of a video
    await playFromFileOnly(native);
    await native.setProperty('volume-max', '200');
  }

  @override
  Stream<Duration> get positionStream => _player.stream.position;
  @override
  Stream<bool> get playingStream => _player.stream.playing;
  @override
  Stream<void> get partEndedStream => _ended.stream;
  @override
  Stream<String> get errorStream => _player.stream.error;

  @override
  Future<void> playPart(String uri, Duration start, Duration end) async {
    await _ready;
    await _player.open(Media(uri, start: start, end: end));
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> resume() => _player.play();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setGain(double gain) => _player.setVolume((gain * 100).clamp(0, 200).toDouble());
  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    for (final s in _subs) {
      await s.cancel();
    }
    await _ended.close();
    await _player.dispose();
  }
}

// ---- Saving --------------------------------------------------------------------------------------------------

/// What happened to a save.
sealed class MakeEvent {
  const MakeEvent();
}

/// 0..1 (making the file; the copy into Music is the last moment).
class MakeProgress extends MakeEvent {
  const MakeProgress(this.fraction);

  final double fraction;
}

class MakeDone extends MakeEvent {
  const MakeDone({required this.uri, required this.inMusic, required this.duration, required this.sizeBytes});

  /// content:// (Android 10+) or the file path in the app's own folder (Android 7–9).
  final String uri;
  final bool inMusic;
  final Duration duration;
  final int sizeBytes;
}

enum MakeProblem { storageFull, failed, cancelled }

class MakeFailed extends MakeEvent {
  const MakeFailed(this.problem);

  final MakeProblem problem;
}

class MakeTask {
  MakeTask(this.events, this.cancel);

  /// Ends with one [MakeDone] or [MakeFailed].
  final Stream<MakeEvent> events;
  final void Function() cancel;
}

abstract interface class ClipMaker {
  /// Makes the new file from [parts] and saves it as "[name].m4a" (or .mp3: a copied MP3 stays one) in Music → MICBOL Player.
  /// [folder]: a folder inside Music › MICBOL Player (notes folders), else the main one.
  MakeTask make({required List<ExportSpec> parts, required String name, required ExportQuality quality, String? folder});
}

/// The real one: AudioExporter.kt (Media3) makes it in the app's cache, MediaSaver.kt copies it into Music,
/// then the cache copy is deleted.
class NativeClipMaker implements ClipMaker {
  NativeClipMaker(this._exporter, this._saver);

  final AudioExportChannel _exporter;
  final MediaSaverChannel _saver;

  @override
  MakeTask make({required List<ExportSpec> parts, required String name, required ExportQuality quality, String? folder}) {
    final length = parts.fold(Duration.zero, (sum, s) => sum + s.length);
    final job = _exporter.export(
      parts: [
        for (final s in parts)
          ExportPart(uri: s.uri, start: s.start, end: s.end, fadeIn: s.fadeIn, fadeOut: s.fadeOut, gain: s.gain),
      ],
      outName: '$name.m4a',
      bitrateKbps: quality.kbps,
      expectedBytes: quality.estimateBytes(length),
      copy: quality == ExportQuality.original,
    );
    var cancelled = false;
    final controller = StreamController<MakeEvent>();
    StreamSubscription<JobEvent>? sub;

    Future<void> finish(MakeEvent event) async {
      if (controller.isClosed) return;
      controller.add(event);
      await controller.close();
    }

    Future<void> save(JobEvent done) async {
      final path = done.data['path'] as String? ?? '';
      try {
        if (cancelled) return await finish(const MakeFailed(MakeProblem.cancelled));
        final saved = await _saver.saveAudio(
          path: path,
          displayName: '$name${p.extension(path).isEmpty ? '.m4a' : p.extension(path)}',
          folder: folder,
        );
        await finish(
          MakeDone(
            uri: saved.uri,
            inMusic: saved.location == SaveLocation.music,
            duration: Duration(milliseconds: (done.data['outputDurationMs'] as num?)?.toInt() ?? length.inMilliseconds),
            sizeBytes: (done.data['fileSizeBytes'] as num?)?.toInt() ?? 0,
          ),
        );
      } on Object catch (e) {
        final full = e is PlatformException && e.code == 'storage_full';
        await finish(MakeFailed(full ? MakeProblem.storageFull : MakeProblem.failed));
      } finally {
        // The copy in the app's cache is no longer needed.
        try {
          if (path.isNotEmpty) File(path).deleteSync();
        } on Object {
          // already gone
        }
      }
    }

    controller.onListen = () {
      sub = job.events.listen((e) {
        switch (e.type) {
          case JobEventType.progress:
            if (!controller.isClosed) controller.add(MakeProgress((e.progress ?? 0) * 0.97));
          case JobEventType.done:
            if (!controller.isClosed) controller.add(const MakeProgress(0.98));
            unawaited(save(e));
          case JobEventType.cancelled:
            unawaited(finish(const MakeFailed(MakeProblem.cancelled)));
          case JobEventType.error:
            unawaited(finish(MakeFailed(e.errorCode == 'storage_full' ? MakeProblem.storageFull : MakeProblem.failed)));
        }
      });
    };
    controller.onCancel = () => sub?.cancel();

    return MakeTask(controller.stream, () {
      cancelled = true;
      unawaited(_exporter.cancel(job.jobId).catchError((Object _) {}));
    });
  }
}

// ---- Providers ---------------------------------------------------------------------------------------------------

final waveformSourceProvider = Provider<WaveformSource>((ref) => NativeWaveformSource(ref.watch(waveformProvider)));

/// A new preview player for each editor (closed with it).
final editorPlayerFactoryProvider = Provider<EditorPlayer Function()>((_) => MediaKitEditorPlayer.new);

final clipMakerProvider = Provider<ClipMaker>(
  (ref) => NativeClipMaker(ref.watch(audioExportProvider), ref.watch(mediaSaverProvider)),
);
