import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../../../core/media/queue_item.dart';

/// What the notification, lock screen, headphone and Bluetooth buttons can ask for.
abstract interface class PlayerCommands {
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> next();
  Future<void> previous();
  Future<void> forward();
  Future<void> rewind();
  Future<void> stop();
}

/// Thin bridge to Android's media session (audio_service). All decisions stay in PlayerController:
/// button presses go to [commands]; the controller shows its state with [show].
class MicbolAudioHandler extends BaseAudioHandler with SeekHandler {
  PlayerCommands? commands;

  /// True while a video plays (phone test round 1): the lock screen shows the video, its buttons control it, and
  /// the music player stays quiet (it must not overwrite the video's notification).
  bool videoOwnsSession = false;

  /// Shows the current song and state in the notification / lock screen. [item] null = nothing playing.
  void show({
    required QueueItem? item,
    required bool playing,
    required bool buffering,
    required Duration position,
    required Duration duration,
    required double speed,
    int forwardSeconds = 30,
  }) {
    if (item == null) {
      mediaItem.add(null);
      playbackState.add(PlaybackState(processingState: AudioProcessingState.idle));
      return;
    }
    final length = duration > Duration.zero ? duration : item.duration;
    final current = mediaItem.value;
    if (current == null || current.id != item.uri || current.duration != length) {
      mediaItem.add(
        MediaItem(
          id: item.uri,
          title: item.title,
          artist: item.artist,
          album: item.album,
          duration: length,
          // Only phone files have a picture to read; a plain file path (a notes sample) has none.
          artUri: item.uri.startsWith('content://') ? Uri.parse(item.uri) : null,
          // Album art is read with Android's own thumbnail reader (content:// audio files).
          extras: const {'loadThumbnailUri': true},
        ),
      );
    }
    playbackState.add(
      PlaybackState(
        controls: notificationButtons(playing: playing, forwardSeconds: forwardSeconds),
        systemActions: const {MediaAction.seek, MediaAction.fastForward, MediaAction.rewind},
        androidCompactActionIndices: const [1, 2, 3],
        processingState: buffering ? AudioProcessingState.buffering : AudioProcessingState.ready,
        playing: playing,
        updatePosition: position,
        speed: speed,
      ),
    );
  }

  /// The notification buttons (phone test round 5: "the 10 seconds seek doesn't show on the notification").
  /// Back 10 s · previous · play/pause · next · forward [forwardSeconds] s. Android 13+ shows previous/play/next and
  /// the first two of the others (back and forward); older phones show all five. While paused, Stop takes the place
  /// of forward, so the notification can be closed on older phones too.
  static List<MediaControl> notificationButtons({required bool playing, int forwardSeconds = 30}) => [
    _back10,
    MediaControl.skipToPrevious,
    if (playing) MediaControl.pause else MediaControl.play,
    MediaControl.skipToNext,
    if (playing) (forwardSeconds == 10 ? _forward10 : _forward30) else MediaControl.stop,
  ];

  static const _back10 = MediaControl(
    androidIcon: 'drawable/ic_notif_replay_10',
    label: 'Back 10 seconds',
    action: MediaAction.rewind,
  );
  static const _forward30 = MediaControl(
    androidIcon: 'drawable/ic_notif_forward_30',
    label: 'Forward 30 seconds',
    action: MediaAction.fastForward,
  );
  static const _forward10 = MediaControl(
    androidIcon: 'drawable/ic_notif_forward_10',
    label: 'Forward 10 seconds',
    action: MediaAction.fastForward,
  );

  @override
  Future<void> play() async => commands?.play();
  @override
  Future<void> pause() async => commands?.pause();
  @override
  Future<void> seek(Duration position) async => commands?.seek(position);
  @override
  Future<void> skipToNext() async => commands?.next();
  @override
  Future<void> skipToPrevious() async => commands?.previous();
  @override
  Future<void> fastForward() async => commands?.forward();
  @override
  Future<void> rewind() async => commands?.rewind();

  @override
  Future<void> stop() async {
    await commands?.stop();
    await super.stop();
  }

  /// Swiping the app away from recent apps while paused: stop so the notification goes away.
  @override
  Future<void> onTaskRemoved() async {
    if (!(playbackState.value.playing)) await stop();
  }
}
