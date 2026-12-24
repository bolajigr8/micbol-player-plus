import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_export_channel.dart';
import 'deleter_channel.dart';
import 'file_picker_channel.dart';
import 'media_job.dart';
import 'media_library_channel.dart';
import 'media_saver_channel.dart';
import 'ringtone_channel.dart';
import 'save_work_channel.dart';
import 'share_channel.dart';
import 'video_window_channel.dart';
import 'waveform_channel.dart';

/// Native helpers, as providers so tests can swap in fakes.
final jobStreamsProvider = Provider<JobStreams>((_) => JobStreams.native());
final filePickerProvider = Provider<FilePickerChannel>((_) => const FilePickerChannel());
final audioExportProvider = Provider<AudioExportChannel>((ref) => AudioExportChannel(ref.watch(jobStreamsProvider)));
final waveformProvider = Provider<WaveformChannel>((ref) => WaveformChannel(ref.watch(jobStreamsProvider)));
final mediaSaverProvider = Provider<MediaSaverChannel>((_) => const MediaSaverChannel());

/// The "Saving…" notification (phone test round 3: saves go on in the background).
final saveWorkProvider = Provider<SaveWorkChannel>((_) => const SaveWorkChannel());
final mediaLibraryChannelProvider = Provider<MediaLibraryChannel>((_) => const MediaLibraryChannel());
final videoWindowProvider = Provider<VideoWindowChannel>((_) => const VideoWindowChannel());
final shareProvider = Provider<ShareChannel>((_) => const ShareChannel());
final ringtoneProvider = Provider<RingtoneChannel>((_) => const RingtoneChannel());

/// The app's version ("1.0.0"), or null when unknown (tests).
final appVersionProvider = FutureProvider<String?>((_) async {
  try {
    return await NativeChannels.app.invokeMethod<String>('version');
  } on Object {
    return null;
  }
});

/// One time Android closed the app (AppExits.kt).
class AppExit {
  const AppExit({required this.reason, required this.at, required this.memoryMb});

  final String reason;
  final DateTime at;
  final int memoryMb;
}

/// The last times the PHONE closed the app (not the person), newest first. Only shown, never sent.
final appExitsProvider = FutureProvider.autoDispose<List<AppExit>>((_) async {
  try {
    final list = await NativeChannels.app.invokeListMethod<Map<Object?, Object?>>('lastExits') ?? const [];
    return [
      for (final m in list)
        if (!const {'user', 'self', 'other'}.contains(m['reason']))
          AppExit(
            reason: m['reason'] as String? ?? '',
            at: DateTime.fromMillisecondsSinceEpoch((m['atMs'] as num?)?.toInt() ?? 0),
            memoryMb: (m['memoryMb'] as num?)?.toInt() ?? 0,
          ),
    ];
  } on Object {
    return const [];
  }
});

final deleterProvider = Provider<DeleterChannel>((_) => const DeleterChannel());
