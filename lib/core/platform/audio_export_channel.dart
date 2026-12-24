import 'package:flutter/services.dart';

import 'media_job.dart';

/// One piece of a source file to keep. No [start]/[end] = the whole file.
class ExportPart {
  const ExportPart({
    required this.uri,
    this.start,
    this.end,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.gain = 1.0,
  });

  final String uri;
  final Duration? start;
  final Duration? end;

  /// Editor (S5) only: fades and volume of this piece (used when a quality is given to [AudioExportChannel.export]).
  final Duration fadeIn;
  final Duration fadeOut;
  final double gain;

  Map<String, Object?> toMap() => {
    'uri': uri,
    if (start != null) 'startMs': start!.inMilliseconds,
    if (end != null) 'endMs': end!.inMilliseconds,
    if (fadeIn > Duration.zero) 'fadeInMs': fadeIn.inMilliseconds,
    if (fadeOut > Duration.zero) 'fadeOutMs': fadeOut.inMilliseconds,
    if (gain != 1.0) 'gain': gain,
  };
}

/// Dart side of AudioExporter.kt: cut / join to a new M4A file in the app's cache.
class AudioExportChannel {
  AudioExportChannel(this._jobs, [this._channel = NativeChannels.export]);

  final JobStreams _jobs;
  final MethodChannel _channel;

  /// Starts an export. Listen to the returned stream: progress events, then done / error / cancelled.
  /// The returned job id can be passed to [cancel].
  /// [bitrateKbps] (editor): re-encode every piece at this quality with its fades and volume.
  /// [copy]: take the sound as it is, without encoding (very fast; no fades or volume). The phone encodes at
  /// [bitrateKbps] instead when the files can't be copied.
  /// [expectedBytes]: lets the phone refuse at once ("storage_full") when there isn't room.
  ({String jobId, Stream<JobEvent> events}) export({
    required List<ExportPart> parts,
    required String outName,
    int? bitrateKbps,
    int? expectedBytes,
    bool copy = false,
  }) {
    final jobId = _jobs.newJobId('export');
    final events = _jobs.run(
      jobId,
      () => _channel.invokeMethod<void>('start', {
        'jobId': jobId,
        'outName': outName,
        'parts': [for (final p in parts) p.toMap()],
        'bitrateKbps': ?bitrateKbps,
        'expectedBytes': ?expectedBytes,
        if (copy) 'copy': true,
      }),
    );
    return (jobId: jobId, events: events);
  }

  Future<void> cancel(String jobId) => _channel.invokeMethod<void>('cancel', {'jobId': jobId});
}
