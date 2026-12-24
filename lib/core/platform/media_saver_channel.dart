import 'package:flutter/services.dart';

import 'media_job.dart';

enum SaveLocation { music, appFolder }

class SavedMedia {
  const SavedMedia({required this.uri, required this.location});
  final String uri;
  final SaveLocation location;
}

/// Dart side of MediaSaver.kt: copies a finished file into Music/MICBOL Player (Android 10+).
class MediaSaverChannel {
  const MediaSaverChannel([this._channel = NativeChannels.saver]);

  final MethodChannel _channel;

  /// [folder]: a folder inside Music › MICBOL Player, e.g. "Notes/My series" (phone test round 4).
  Future<SavedMedia> saveAudio({required String path, required String displayName, String? folder}) async {
    final result = await _channel.invokeMapMethod<String, Object?>('saveAudio', {
      'path': path,
      'displayName': displayName,
      'folder': ?folder,
    });
    if (result == null) throw PlatformException(code: 'save_failed', message: 'No answer from the phone');
    return SavedMedia(
      uri: result['uri'] as String? ?? '',
      location: result['location'] == 'music' ? SaveLocation.music : SaveLocation.appFolder,
    );
  }
}
