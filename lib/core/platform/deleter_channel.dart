import 'package:flutter/services.dart';

import 'media_job.dart';

/// How a delete went.
enum DeleteResult { deleted, cancelled, notSupported, failed }

/// Dart side of MediaDeleter.kt (phone test round 1). Android always asks the person before a file is deleted.
class DeleterChannel {
  const DeleterChannel([this._channel = NativeChannels.deleter]);

  final MethodChannel _channel;

  /// False on Android 7–9 (Delete would need an old storage permission, which the app does not ask for).
  Future<bool> canDelete() async {
    try {
      return await _channel.invokeMethod<bool>('canDelete') ?? false;
    } on Object {
      return false;
    }
  }

  /// [uris]: content:// addresses from the phone's music / video lists.
  Future<DeleteResult> delete(List<String> uris) async {
    try {
      final r = await _channel.invokeMethod<String>('delete', {'uris': uris});
      return r == 'deleted' ? DeleteResult.deleted : DeleteResult.cancelled;
    } on PlatformException catch (e) {
      return e.code == 'not_supported' ? DeleteResult.notSupported : DeleteResult.failed;
    } on MissingPluginException {
      return DeleteResult.failed;
    }
  }
}
