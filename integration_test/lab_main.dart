// A lab for the emulator / phone (not part of the app): times the native work on long files and prints it.
//   flutter run -d <device> -t integration_test/lab_main.dart     (then: adb shell pm grant … READ_MEDIA_*)
// Needs the files long5h.m4a / long5h.mp3 / long5h.mp4 / p.m4a on the phone.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:micbol_player/core/platform/media_job.dart';
import 'package:micbol_player/core/platform/waveform_channel.dart';
import 'package:micbol_player/features/player/services/engine_settings.dart';

final JobStreams jobs = JobStreams.native();

void say(String text) => debugPrint('LAB $text');

Future<List<Map<Object?, Object?>>> scan(String kind) async {
  while (true) {
    try {
      final list = await NativeChannels.library.invokeListMethod<Map<Object?, Object?>>('scan', {'kind': kind});
      if (list != null && list.isNotEmpty) return list;
    } on Object {
      // access not given yet
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
}

Future<JobEvent?> run(String kind, Map<String, Object?> args, {void Function(JobEvent e, int ms)? onEvent}) async {
  final id = jobs.newJobId(kind);
  final watch = Stopwatch()..start();
  JobEvent? last;
  final channel = kind == 'wave' ? NativeChannels.waveform : NativeChannels.export;
  await for (final e in jobs.run(id, () => channel.invokeMethod<void>('start', {'jobId': id, ...args}))) {
    onEvent?.call(e, watch.elapsedMilliseconds);
    last = e;
  }
  return last;
}

/// 10 letters: how loud each tenth of the picture is (0–9).
String shape(JobEvent e) {
  final p = WaveformChannel.peaksOf(e);
  if (p.isEmpty) return '-';
  const n = 60;
  return [
    for (var i = 0; i < n; i++)
      (p.sublist(i * p.length ~/ n, (i + 1) * p.length ~/ n).reduce((a, b) => a > b ? a : b) * 9).round(),
  ].join();
}

/// Plays the 5 h file with the engine's own settings and with ours: how memory and storage grow.
Future<void> soak(String uri) async {
  MediaKit.ensureInitialized();
  final cache = Directory.systemTemp.parent;
  int diskMb() {
    var bytes = 0;
    for (final f in cache.listSync(recursive: true, followLinks: false)) {
      try {
        if (f is File) bytes += f.lengthSync();
      } on Object {
        // gone meanwhile
      }
    }
    return bytes ~/ (1024 * 1024);
  }

  for (final ours in [true, false]) {
    final player = Player(configuration: const PlayerConfiguration(vo: 'null'));
    final native = player.platform! as NativePlayer;
    if (ours) await playFromFileOnly(native);
    await player.open(Media(uri));
    for (var i = 0; i <= 8; i++) {
      final open = Directory('/proc/self/fd')
          .listSync(followLinks: false)
          .map((f) {
            try {
              final to = Link(f.path).targetSync();
              return to.contains('mpv') || to.contains('deleted')
                  ? '$to ${File(f.path).lengthSync() ~/ 1048576} MB'
                  : '';
            } on Object {
              return '';
            }
          })
          .where((t) => t.isNotEmpty);
      say(
        'soak ours=$ours ${i * 15} s: memory ${ProcessInfo.currentRss ~/ 1048576} MB, app storage ${diskMb()} MB, '
        'read ahead ${await native.getProperty('demuxer-cache-duration')} s, at ${player.state.position.inSeconds} s, $open',
      );
      await Future<void>.delayed(const Duration(seconds: 15));
    }
    await player.dispose();
    await Future<void>.delayed(const Duration(seconds: 3));
  }
}

Future<void> lab() async {
  final audio = await scan('audio');
  final video = await scan('video');
  say('music list: ${[for (final a in audio) '${a['displayName']} (${a['title']})']}');
  say('video list: ${[for (final v in video) v['displayName']]}');
  String uri(String name) => [...audio, ...video].firstWhere((e) => '${e['displayName']}' == name)['uri']! as String;

  for (final name in ['p.mp3', 'long5h.mp3', 'q.opus', 'q.ogg', 'q.flac', 'q.wav', 'q.aac', 'q.mkv', 'long5h.mp4']) {
    final marks = <String>[];
    final done = await run(
      'wave',
      {'uri': uri(name), 'buckets': 12000},
      onEvent: (e, ms) {
        if (e.data['durationMs'] != null && marks.isEmpty) marks.add('length known $ms ms');
        if (e.data['peaks'] != null && marks.length == 1) marks.add('first picture $ms ms');
        if (e.isFinal) marks.add('${e.type.name} $ms ms');
      },
    );
    say('wave $name: ${marks.join(', ')} ${done?.data['message'] ?? ''}');
    if (done != null) say('  ${shape(done)}');
  }
  final part = await run('wave', {'uri': uri('long5h.mp4'), 'buckets': 1200, 'startMs': 8940000, 'endMs': 9060000});
  say('detail 2 min in the middle of the 5 h video: ${part?.data['elapsedMs']} ms  ${part == null ? '' : shape(part)}');

  const h = 3600000;
  for (final (name, from, to) in [
    ('long5h.mp4', 1 * h, 2 * h),
    ('long5h.mp3', 1 * h, 2 * h),
    for (final q in ['q.opus', 'q.ogg', 'q.flac', 'q.wav', 'q.aac', 'q.mkv']) (q, 25000, 95000),
    ('p.m4a', 290000, 310000),
  ]) {
    for (final copy in [true, if (name == 'p.m4a') false]) {
      final done = await run('export', {
        'outName': 'lab.m4a',
        'parts': [
          {'uri': uri(name), 'startMs': from, 'endMs': to},
        ],
        'bitrateKbps': 64,
        if (copy) 'copy': true,
      });
      say(
        'save $name ${(to - from) ~/ 60000} min copy=$copy: ${done?.type.name} ${done?.data['elapsedMs']} ms, '
        'length ${done?.data['outputDurationMs']}, ${done?.data['fileSizeBytes']} bytes ${done?.data['message'] ?? ''}',
      );
      final path = done?.data['path'] as String?;
      if (path != null) {
        final check = await run('wave', {'uri': Uri.file(path).toString(), 'buckets': 1500});
        if (check != null) say('  result: ${shape(check)}');
        try {
          final dir = await Directory('/sdcard/Music/LabOut').create();
          await File(path).copy('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_${path.split('/').last}');
        } on Object catch (e) {
          say('  not copied: $e');
        }
        if (File(path).existsSync()) File(path).deleteSync();
      }
    }
  }
  await soak(uri('long5h.mp4'));
  say('finished');
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('Lab'))),
    ),
  );
  unawaited(lab());
}
