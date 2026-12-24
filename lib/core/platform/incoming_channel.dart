import 'package:flutter/services.dart';

import 'file_picker_channel.dart';
import 'media_job.dart';

/// Files another app handed to MICBOL Player (S6).
class IncomingBatch {
  const IncomingBatch({required this.shared, required this.files});

  factory IncomingBatch.fromMap(Map<Object?, Object?> map) => IncomingBatch(
    shared: map['action'] == 'send',
    files: [
      for (final f in (map['files'] as List<Object?>? ?? const []))
        if (f is Map<Object?, Object?>) _withKind(PickedMedia.fromMap(f)),
    ],
  );

  /// "Share to" (true) or "Open with" (false).
  final bool shared;
  final List<PickedMedia> files;

  /// When the phone couldn't read the picture track, the file type still tells a video.
  static PickedMedia _withKind(PickedMedia m) => m.hasVideo || !(m.mimeType ?? '').startsWith('video/')
      ? m
      : PickedMedia(
          uri: m.uri,
          name: m.name,
          sizeBytes: m.sizeBytes,
          mimeType: m.mimeType,
          durationMs: m.durationMs,
          hasVideo: true,
        );
}

/// Dart side of IncomingFiles.kt.
class IncomingChannel {
  const IncomingChannel([this._events = NativeChannels.incoming]);

  final EventChannel _events;

  Stream<IncomingBatch> get batches =>
      _events.receiveBroadcastStream().map((e) => IncomingBatch.fromMap(e as Map<Object?, Object?>));
}
