import 'package:flutter/services.dart';

import 'media_job.dart';

/// How a share went.
enum ShareResult { opened, noWhatsapp, failed }

/// Dart side of ShareHelper.kt: sends a saved clip to WhatsApp or any app (Android's own share screen).
class ShareChannel {
  const ShareChannel([this._channel = NativeChannels.share]);

  final MethodChannel _channel;

  /// [target]: the saved clip's content:// address or (Android 7–9) its file path.
  Future<ShareResult> share(String target, {String title = '', bool whatsapp = false}) async {
    try {
      await _channel.invokeMethod<void>('share', {'target': target, 'title': title, 'whatsapp': whatsapp});
      return ShareResult.opened;
    } on PlatformException catch (e) {
      return e.code == 'no_whatsapp' ? ShareResult.noWhatsapp : ShareResult.failed;
    } on MissingPluginException {
      return ShareResult.failed;
    }
  }

  /// Sends plain text to any app (Android's share screen), e.g. the notes prompt to Gemini or ChatGPT.
  Future<ShareResult> shareText(String text) async {
    try {
      await _channel.invokeMethod<void>('shareText', {'text': text});
      return ShareResult.opened;
    } on PlatformException {
      return ShareResult.failed;
    } on MissingPluginException {
      return ShareResult.failed;
    }
  }
}
