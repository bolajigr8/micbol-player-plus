import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../logic/notes_script.dart';
import '../logic/pronouncer.dart';
import '../logic/spoken_text.dart';
import 'voice_pack.dart';

/// What to make: the notes as words and pauses, the voice, and where the WAV goes.
class SpeechJob {
  const SpeechJob({
    required this.folder,
    required this.parts,
    required this.speaker,
    required this.speed,
    required this.wavPath,
    this.maxSentences,
  });

  /// The voice files.
  final String folder;
  final List<ScriptPart> parts;
  final int speaker;
  final double speed;
  final String wavPath;

  /// A short sample: only this many sentences.
  final int? maxSentences;

  /// Plain values only: it is sent to another isolate.
  Map<String, Object?> toMessage() => {
    'folder': folder,
    'speaker': speaker,
    'speed': speed,
    'wav': wavPath,
    'max': maxSentences,
    'parts': [
      for (final part in parts)
        switch (part) {
          PausePart(:final length) => {'pause': length.inMilliseconds},
          SpeakPart(:final text, :final slow) => {'say': text, 'slow': slow},
        },
    ],
  };
}

sealed class SpeechEvent {
  const SpeechEvent();
}

/// [done] of [total] sentences are spoken.
final class SpeechProgress extends SpeechEvent {
  const SpeechProgress(this.done, this.total);

  final int done;
  final int total;
}

final class SpeechDone extends SpeechEvent {
  const SpeechDone(this.length);

  final Duration length;
}

/// [code]: "no_voice" (files missing), "nothing_to_say", "storage_full", "cancelled" or "failed".
final class SpeechFailed extends SpeechEvent {
  const SpeechFailed(this.code);

  final String code;
}

class SpeechTask {
  SpeechTask(this.events, this.cancel);

  /// Ends with one [SpeechDone] or [SpeechFailed].
  final Stream<SpeechEvent> events;
  final void Function() cancel;
}

abstract interface class SpeechMaker {
  SpeechTask make(SpeechJob job);
}

/// The real voice: sherpa-onnx with Kokoro, in its own isolate so the app stays smooth.
class SherpaSpeechMaker implements SpeechMaker {
  @override
  SpeechTask make(SpeechJob job) {
    final controller = StreamController<SpeechEvent>();
    final fromWorker = ReceivePort();
    final exits = ReceivePort();
    SendPort? toWorker;
    Isolate? worker;
    var finished = false;

    void finish(SpeechEvent event) {
      if (finished) return;
      finished = true;
      controller.add(event);
      unawaited(controller.close());
      fromWorker.close();
      exits.close();
    }

    fromWorker.listen((message) {
      if (message is SendPort) {
        toWorker = message;
        return;
      }
      if (message is! List || message.isEmpty) return;
      switch (message[0]) {
        case 'progress':
          if (!finished) controller.add(SpeechProgress(message[1] as int, message[2] as int));
        case 'done':
          finish(SpeechDone(Duration(milliseconds: message[1] as int)));
        case 'failed':
          finish(SpeechFailed(message[1] as String));
      }
    });
    // The worker died without a word (out of memory, usually). Its last message may still be on the way: wait a moment.
    exits.listen((_) => Future<void>.delayed(const Duration(seconds: 1), () => finish(const SpeechFailed('failed'))));

    unawaited(() async {
      try {
        worker = await Isolate.spawn(
          _work,
          [fromWorker.sendPort, job.toMessage()],
          onExit: exits.sendPort,
          debugName: 'notes-voice',
        );
      } on Object {
        finish(const SpeechFailed('failed'));
      }
    }());

    return SpeechTask(controller.stream, () {
      // Asked to stop between two sentences (the voice can't be stopped in the middle of one).
      toWorker?.send('cancel');
      Future<void>.delayed(const Duration(seconds: 20), () {
        if (!finished) {
          worker?.kill(priority: Isolate.immediate);
          finish(const SpeechFailed('cancelled'));
        }
      });
    });
  }
}

/// The worker: reads the voice files, works out the sounds and writes the WAV. Talks only through [args][0].
Future<void> _work(List<Object?> args) async {
  final out = args[0]! as SendPort;
  final job = args[1]! as Map<String, Object?>;
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  var cancelled = false;
  inbox.listen((m) {
    if (m == 'cancel') cancelled = true;
  });

  final folder = job['folder']! as String;
  final wavPath = job['wav']! as String;
  sherpa.OfflineTts? tts;
  WavWriter? wav;
  try {
    String file(String name) => p.join(folder, name);
    for (final (name, _) in VoicePack.files) {
      if (!File(file(name)).existsSync()) {
        out.send(['failed', 'no_voice']);
        return;
      }
    }

    // The sounds of every sentence first, so the progress is known.
    final lexicon = Lexicon.parse(await File(file(VoicePack.lexicon)).readAsString());
    final symbols = <String>{
      for (final line in await File(file(VoicePack.tokens)).readAsLines())
        if (line.lastIndexOf(' ') > 0) line.substring(0, line.lastIndexOf(' ')),
    };
    final pronouncer = Pronouncer(lexicon, symbols: symbols);
    final max = job['max'] as int?;
    final steps = <Object>[]; // int = silence in ms; (String, bool) = sounds, slow
    var sentences = 0;
    for (final part in job['parts']! as List<Object?>) {
      if (max != null && sentences >= max) break;
      final map = part! as Map<Object?, Object?>;
      final pause = map['pause'] as int?;
      if (pause != null) {
        steps.add(pause);
        continue;
      }
      for (final sentence in splitSentences(spokenText(map['say']! as String))) {
        if (max != null && sentences >= max) break;
        final sounds = pronouncer.sentence(sentence);
        if (sounds.replaceAll(RegExp(r'[\s.,!?;:…—()“”]'), '').isEmpty) continue;
        steps
          ..add((sounds, map['slow'] == true))
          ..add(NotesPauses.sentence.inMilliseconds);
        sentences++;
      }
    }
    if (sentences == 0) {
      out.send(['failed', 'nothing_to_say']);
      return;
    }

    sherpa.initBindings();
    tts = sherpa.OfflineTts(
      sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          kokoro: sherpa.OfflineTtsKokoroModelConfig(
            model: file(VoicePack.model),
            voices: file(VoicePack.voices),
            tokens: file(VoicePack.tokens),
            lexicon: file(VoicePack.lexicon),
          ),
          numThreads: 2,
        ),
      ),
    );
    final speaker = job['speaker']! as int;
    final speed = (job['speed']! as num).toDouble();
    final writer = wav = WavWriter(wavPath, sampleRate: tts.sampleRate);
    var done = 0;
    out.send(['progress', 0, sentences]);
    for (final step in steps) {
      if (step is int) {
        writer.silence(Duration(milliseconds: step));
        continue;
      }
      final (sounds, slow) = step as (String, bool);
      final audio = tts.generateWithConfig(
        text: '',
        config: sherpa.OfflineTtsGenerationConfig(
          sid: speaker,
          speed: speed * (slow ? slowFactor : 1),
          phonemeCodepoints: [sounds.runes.toList()],
        ),
      );
      writer.add(audio.samples);
      done++;
      out.send(['progress', done, sentences]);
      await Future<void>.delayed(Duration.zero); // lets a "cancel" message in
      if (cancelled) {
        await writer.close();
        wav = null;
        File(wavPath).deleteSync();
        out.send(['failed', 'cancelled']);
        return;
      }
    }
    final length = writer.length;
    await writer.close();
    wav = null;
    out.send(['done', length.inMilliseconds]);
  } on FileSystemException catch (e) {
    out.send(['failed', e.osError?.errorCode == 28 ? 'storage_full' : 'failed']);
  } on Object {
    out.send(['failed', 'failed']);
  } finally {
    tts?.free();
    await wav?.close();
    inbox.close();
  }
}

/// Writes 16-bit mono PCM to a WAV file as it comes; the sizes in the header are filled in at the end.
class WavWriter {
  WavWriter(String path, {required this.sampleRate}) : _file = File(path).openSync(mode: FileMode.write) {
    _file.writeFromSync(_header(0));
  }

  final int sampleRate;
  final RandomAccessFile _file;
  int _samples = 0;
  double _peak = 0;
  bool _closed = false;

  /// The loudest point is raised to about -1 dB at the end (the voice comes out quiet), at most 4 times louder.
  static const double _target = 0.89;
  static const double _mostGain = 4;

  Duration get length => Duration(microseconds: (_samples * 1000000 / sampleRate).round());

  void add(Float32List samples) {
    final pcm = Int16List(samples.length);
    for (var i = 0; i < samples.length; i++) {
      final a = samples[i].abs();
      if (a > _peak) _peak = a;
      final v = (samples[i] * 32767).round();
      pcm[i] = v > 32767 ? 32767 : (v < -32768 ? -32768 : v);
    }
    _file.writeFromSync(pcm.buffer.asUint8List());
    _samples += samples.length;
  }

  void silence(Duration length) {
    final count = (sampleRate * length.inMicroseconds / 1000000).round();
    if (count <= 0) return;
    _file.writeFromSync(Uint8List(count * 2));
    _samples += count;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _louder();
    _file
      ..setPositionSync(0)
      ..writeFromSync(_header(_samples * 2));
    await _file.close();
  }

  /// Makes the whole file evenly louder, in pieces of 64 KB (the file can be long).
  void _louder() {
    if (_peak <= 0) return;
    final gain = (_target / (_peak > 1 ? 1 : _peak)).clamp(1.0, _mostGain);
    if (gain < 1.05) return;
    const piece = 65536;
    var at = 44;
    final end = 44 + _samples * 2;
    while (at < end) {
      final size = end - at < piece ? end - at : piece;
      _file.setPositionSync(at);
      final bytes = _file.readSync(size);
      final pcm = bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.length ~/ 2);
      for (var i = 0; i < pcm.length; i++) {
        final v = (pcm[i] * gain).round();
        pcm[i] = v > 32767 ? 32767 : (v < -32768 ? -32768 : v);
      }
      _file
        ..setPositionSync(at)
        ..writeFromSync(bytes);
      at += size;
    }
  }

  Uint8List _header(int dataBytes) {
    final b = ByteData(44);
    void text(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, Endian.little);
    text(8, 'WAVE');
    text(12, 'fmt ');
    b
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little) // PCM
      ..setUint16(22, 1, Endian.little) // mono
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    b.setUint32(40, dataBytes, Endian.little);
    return b.buffer.asUint8List();
  }
}
