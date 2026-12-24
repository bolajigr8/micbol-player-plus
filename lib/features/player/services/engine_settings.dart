import 'package:media_kit/media_kit.dart';

/// The app only plays files that are already on the phone. media_kit is set up for the internet by default: it keeps
/// a big piece of the file in memory (measured: 16 minutes ahead and about 50 MB for a 5-hour video played as audio).
/// Less memory = Android is less likely to close the app in the background. So: straight from the file.
Future<void> playFromFileOnly(NativePlayer player, {int megabytes = 8, int secondsAhead = 5}) async {
  await player.setProperty('cache', 'no');
  await player.setProperty('cache-on-disk', 'no');
  await player.setProperty('demuxer-readahead-secs', '$secondsAhead');
  await player.setProperty('demuxer-max-bytes', '${megabytes * 1024 * 1024}');
  await player.setProperty('demuxer-max-back-bytes', '${2 * 1024 * 1024}');
}
