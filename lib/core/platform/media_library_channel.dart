import 'package:flutter/services.dart';

import 'media_job.dart';

/// Dart side of MediaLibrary.kt: reads the phone's audio/video list (read-only), thumbnails, change events.
class MediaLibraryChannel {
  const MediaLibraryChannel([this._channel = NativeChannels.library, this._changes = NativeChannels.libraryChanges]);

  final MethodChannel _channel;
  final EventChannel _changes;

  /// Android version number (e.g. 34 = Android 14). Decides which permission to ask for.
  Future<int> sdkInt() async => await _channel.invokeMethod<int>('sdkInt') ?? 0;

  /// All rows of one kind ('audio' or 'video'). Throws [PlatformException] with code `no_access` or `scan_failed`.
  Future<List<Map<Object?, Object?>>> scan(String kind) async {
    final rows = await _channel.invokeListMethod<Object?>('scan', {'kind': kind});
    return [for (final row in rows ?? const <Object?>[]) row! as Map<Object?, Object?>];
  }

  /// Small JPEG picture of a video or song (album art). Null when there is none.
  Future<Uint8List?> thumbnail(String uri, {int size = 160}) async {
    try {
      return await _channel.invokeMethod<Uint8List>('thumbnail', {'uri': uri, 'size': size});
    } on PlatformException {
      return null;
    }
  }

  /// Fires (at most every 1.5 s) when files are added, changed or deleted on the phone.
  Stream<void> changes() => _changes.receiveBroadcastStream().map((_) {});
}
