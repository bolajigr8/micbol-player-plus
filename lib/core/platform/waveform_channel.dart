import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'media_job.dart';

/// Dart side of WaveformReader.kt: loudest value (0..1) per block of the file.
class WaveformChannel {
  WaveformChannel(this._jobs, [this._channel = NativeChannels.waveform]);

  final JobStreams _jobs;
  final MethodChannel _channel;

  /// [start] / [end]: only this part of the file (zoomed in); otherwise all of it.
  ({String jobId, Stream<JobEvent> events}) read({
    required String uri,
    int buckets = 1000,
    Duration? start,
    Duration? end,
  }) {
    final jobId = _jobs.newJobId('wave');
    final events = _jobs.run(
      jobId,
      () => _channel.invokeMethod<void>('start', {
        'jobId': jobId,
        'uri': uri,
        'buckets': buckets,
        'startMs': ?start?.inMilliseconds,
        'endMs': ?end?.inMilliseconds,
      }),
    );
    return (jobId: jobId, events: events);
  }

  Future<void> cancel(String jobId) => _channel.invokeMethod<void>('cancel', {'jobId': jobId});

  /// The file's length, when this event tells it (the first event of every reading does).
  static Duration? lengthOf(JobEvent event) {
    final ms = (event.data['durationMs'] as num?)?.toInt() ?? 0;
    return ms > 0 ? Duration(milliseconds: ms) : null;
  }

  /// The peaks inside a "done" event (or so far, in a "progress" event).
  static Float32List peaksOf(JobEvent done) {
    final raw = done.data['peaks'];
    if (raw is Float32List) return raw;
    if (raw is List) return Float32List.fromList([for (final v in raw) (v as num).toDouble()]);
    return Float32List(0);
  }
}
