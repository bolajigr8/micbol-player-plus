import 'package:audio_service/audio_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/services/storage_service.dart';
import '../features/player/data/player_rules.dart';
import '../features/player/providers/player_controller.dart';
import '../features/player/services/audio_handler.dart';
import 'app.dart';

/// Initialises everything the app needs before the first frame and returns
/// the root widget, wrapped in its [ProviderScope] (same pattern as ReadIn).
Future<Widget> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Playback engine (libmpv). Must run once before any Player is created.
  MediaKit.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final handler = await _startAudioService();

  return ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs), audioHandlerProvider.overrideWithValue(handler)],
    child: const MicbolApp(),
  );
}

/// Background play + notification / lock-screen controls (S3). If it can't start, music still plays in the app.
Future<MicbolAudioHandler?> _startAudioService() async {
  try {
    return await AudioService.init(
      builder: MicbolAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.micbol.player.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationChannelDescription: 'Player controls while music plays',
        androidNotificationIcon: 'drawable/ic_stat_player',
        // Stay a foreground service while paused: Android 12+ may refuse to restart it from the background
        // (e.g. a Bluetooth play button). The notification has a Stop button to close it.
        androidStopForegroundOnPause: false,
        fastForwardInterval: forwardStep,
        rewindInterval: rewindStep,
      ),
    );
  } on Object catch (error) {
    debugPrint('Audio service did not start: ${error.runtimeType}');
    return null;
  }
}
