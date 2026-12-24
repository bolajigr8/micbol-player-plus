import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/notes/data/speech_maker.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('wav_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  Int16List samplesOf(String path) {
    final bytes = File(path).readAsBytesSync();
    return bytes.buffer.asInt16List(44, (bytes.length - 44) ~/ 2);
  }

  test('a quiet voice is made evenly louder, up to about -1 dB, and the header has the right size', () async {
    final path = '${dir.path}/a.wav';
    final w = WavWriter(path, sampleRate: 24000)
      ..add(Float32List.fromList([0.1, -0.25, 0.05]))
      ..silence(const Duration(milliseconds: 1));
    await w.close();
    final pcm = samplesOf(path);
    expect(pcm.length, 3 + 24);
    expect(pcm[1], closeTo(-0.89 * 32767, 2)); // the loudest point
    expect(pcm[0] / pcm[1], closeTo(0.1 / -0.25, 0.001)); // evenly
    expect(pcm.sublist(3).every((v) => v == 0), isTrue);
    final head = ByteData.sublistView(File(path).readAsBytesSync(), 0, 44);
    expect(head.getUint32(40, Endian.little), (3 + 24) * 2);
  });

  test('never more than 4 times louder; a loud voice stays as it is', () async {
    final quiet = '${dir.path}/q.wav';
    await (WavWriter(quiet, sampleRate: 24000)..add(Float32List.fromList([0.01, -0.02]))).close();
    expect(samplesOf(quiet)[1], closeTo(-0.08 * 32767, 2));

    final loud = '${dir.path}/l.wav';
    await (WavWriter(loud, sampleRate: 24000)..add(Float32List.fromList([0.95, -0.5]))).close();
    expect(samplesOf(loud)[0], closeTo(0.95 * 32767, 1));
  });

  test('a long file is made louder all the way to the end', () async {
    final path = '${dir.path}/long.wav';
    final w = WavWriter(path, sampleRate: 24000);
    for (var i = 0; i < 5; i++) {
      w.add(Float32List.fromList(List.filled(30000, 0.25)));
    }
    await w.close();
    final pcm = samplesOf(path);
    expect(pcm.length, 150000);
    expect(pcm.first, closeTo(0.89 * 32767, 2));
    expect(pcm.last, closeTo(0.89 * 32767, 2));
  });
}
