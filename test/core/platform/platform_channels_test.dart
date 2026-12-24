import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/platform/audio_export_channel.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/media_job.dart';
import 'package:micbol_player/core/platform/media_saver_channel.dart';
import 'package:micbol_player/core/platform/waveform_channel.dart';

/// Answers native calls on [channel] with [handler] and records them in [calls].
void mockChannel(MethodChannel channel, List<MethodCall> calls, Future<Object?> Function(MethodCall) handler) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) {
    calls.add(call);
    return handler(call);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JobEvent.fromMap', () {
    test('reads progress and data', () {
      final e = JobEvent.fromMap({'jobId': 'a', 'type': 'progress', 'progress': 0.5});
      expect(e.type, JobEventType.progress);
      expect(e.progress, 0.5);
      expect(e.isFinal, isFalse);
    });

    test('unknown type becomes an error so a job never hangs', () {
      final e = JobEvent.fromMap({'jobId': 'a', 'type': 'weird'});
      expect(e.type, JobEventType.error);
      expect(e.isFinal, isTrue);
    });
  });

  group('JobStreams', () {
    test('passes only this job\'s events and ends at the final one', () async {
      final native = StreamController<JobEvent>.broadcast();
      final jobs = JobStreams(native.stream);
      final events = <JobEvent>[];
      final done = jobs
          .run('job-1', () async {
            native
              ..add(const JobEvent(jobId: 'other', type: JobEventType.progress, progress: 0.9))
              ..add(const JobEvent(jobId: 'job-1', type: JobEventType.progress, progress: 0.4))
              ..add(const JobEvent(jobId: 'job-1', type: JobEventType.done, data: {'path': '/x.m4a'}));
          })
          .forEach(events.add);
      await done;
      expect(events.map((e) => e.type), [JobEventType.progress, JobEventType.done]);
      expect(events.last.data['path'], '/x.m4a');
      await native.close();
    });

    test('a failing start becomes an error event', () async {
      final jobs = JobStreams(const Stream<JobEvent>.empty());
      final events = await jobs.run('job-2', () async => throw PlatformException(code: 'busy')).toList();
      expect(events.single.type, JobEventType.error);
      expect(events.single.errorCode, 'busy');
    });

    test('job ids are unique', () {
      final jobs = JobStreams(const Stream<JobEvent>.empty());
      expect(jobs.newJobId('x'), isNot(jobs.newJobId('x')));
    });
  });

  test('FilePickerChannel turns native maps into PickedMedia', () async {
    final calls = <MethodCall>[];
    mockChannel(
      NativeChannels.picker,
      calls,
      (_) async => [
        {
          'uri': 'content://a/1',
          'name': 'song.mp3',
          'sizeBytes': 1234,
          'mimeType': 'audio/mpeg',
          'durationMs': 30000,
          'hasVideo': false,
        },
      ],
    );
    final files = await const FilePickerChannel().pick(multiple: true);
    expect(calls.single.arguments, {'multiple': true});
    expect(files.single.name, 'song.mp3');
    expect(files.single.duration, const Duration(seconds: 30));
  });

  test('AudioExportChannel sends parts in milliseconds and returns events', () async {
    final calls = <MethodCall>[];
    final native = StreamController<JobEvent>.broadcast();
    late String jobId;
    mockChannel(NativeChannels.export, calls, (call) async {
      native.add(JobEvent(jobId: jobId, type: JobEventType.done, data: const {'outputDurationMs': 10000}));
      return null;
    });
    final channel = AudioExportChannel(JobStreams(native.stream));
    final job = channel.export(
      parts: const [ExportPart(uri: 'content://a/1', start: Duration(seconds: 10), end: Duration(seconds: 20))],
      outName: 'clip.m4a',
    );
    jobId = job.jobId;
    final events = await job.events.toList();
    expect(events.single.type, JobEventType.done);
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['outName'], 'clip.m4a');
    expect(args['parts'], [
      {'uri': 'content://a/1', 'startMs': 10000, 'endMs': 20000},
    ]);
    await native.close();
  });

  test('WaveformChannel.peaksOf reads Float32List and plain lists', () {
    final a = WaveformChannel.peaksOf(
      JobEvent(
        jobId: 'w',
        type: JobEventType.done,
        data: {
          'peaks': Float32List.fromList([0.5, 1]),
        },
      ),
    );
    final b = WaveformChannel.peaksOf(
      const JobEvent(
        jobId: 'w',
        type: JobEventType.done,
        data: {
          'peaks': [0.25, 0.75],
        },
      ),
    );
    expect(a, [0.5, 1]);
    expect(b, [0.25, 0.75]);
  });

  test('MediaSaverChannel reports where the file went', () async {
    final calls = <MethodCall>[];
    mockChannel(NativeChannels.saver, calls, (_) async => {'uri': 'content://media/1', 'location': 'music'});
    final saved = await const MediaSaverChannel().saveAudio(path: '/cache/x.m4a', displayName: 'x.m4a');
    expect(saved.location, SaveLocation.music);
    expect(calls.single.arguments, {'path': '/cache/x.m4a', 'displayName': 'x.m4a'});
  });
}
