import 'package:flutter/services.dart';

import 'media_job.dart';

/// Dart side of SaveService.kt: the "Saving…" notification that lets a save go on when the app is minimised.
/// Never throws: a missing notification must not stop a save.
class SaveWorkChannel {
  const SaveWorkChannel([this._channel = NativeChannels.saveWork]);

  final MethodChannel _channel;

  /// Call while the app is on screen (the Save button). [voice]: Notes to audio is making an audio (D-37);
  /// [download]: the reading voice is being downloaded (phone test round 4).
  /// [fetch]: the Plus downloader gets a video (D-40).
  Future<void> start(String title, {bool voice = false, bool download = false, bool fetch = false}) => _call('start', {
    'title': title,
    if (voice) 'kind': 'voice',
    if (download) 'kind': 'download',
    if (fetch) 'kind': 'fetch',
  });

  Future<void> progress(String title, int percent) => _call('progress', {'title': title, 'percent': percent});

  /// [result]: "saved" and "failed" leave a short notification; "cancelled" removes it.
  Future<void> stop(String title, String result) => _call('stop', {'title': title, 'result': result});

  Future<void> _call(String method, Map<String, Object?> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on Object {
      // no notification
    }
  }
}
