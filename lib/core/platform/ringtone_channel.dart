import 'package:flutter/services.dart';

import 'media_job.dart';

/// Phone ringtone, notification sound or alarm sound.
enum RingtoneKind { ringtone, notification, alarm }

enum RingtoneResult { done, needsPermission, notInLibrary, failed }

/// Dart side of RingtoneSetter.kt ("Set as ringtone", D-29).
class RingtoneChannel {
  const RingtoneChannel([this._channel = NativeChannels.ringtone]);

  final MethodChannel _channel;

  /// "Modify system settings" is switched on for the app.
  Future<bool> canWrite() async {
    try {
      return await _channel.invokeMethod<bool>('canWrite') ?? false;
    } on Object {
      return false;
    }
  }

  /// Opens the phone's "Modify system settings" screen for this app. False when it couldn't be opened.
  Future<bool> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openSettings');
      return true;
    } on Object {
      return false;
    }
  }

  Future<RingtoneResult> set(String uri, RingtoneKind kind) async {
    try {
      await _channel.invokeMethod<void>('set', {'uri': uri, 'kind': kind.name});
      return RingtoneResult.done;
    } on PlatformException catch (e) {
      return switch (e.code) {
        'no_permission' => RingtoneResult.needsPermission,
        'not_in_library' => RingtoneResult.notInLibrary,
        _ => RingtoneResult.failed,
      };
    } on MissingPluginException {
      return RingtoneResult.failed;
    }
  }
}
