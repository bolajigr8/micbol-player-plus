import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/features/player/services/audio_handler.dart';

void main() {
  // Phone test round 5: "the 10 seconds seek doesn't show on the notification".
  test('playing: back 10 · previous · pause · next · forward 30; the small view shows previous/pause/next', () {
    final b = MicbolAudioHandler.notificationButtons(playing: true);
    expect(b.map((c) => c.action), [
      MediaAction.rewind,
      MediaAction.skipToPrevious,
      MediaAction.pause,
      MediaAction.skipToNext,
      MediaAction.fastForward,
    ]);
    expect(b.first.androidIcon, 'drawable/ic_notif_replay_10');
    expect(b.last.androidIcon, 'drawable/ic_notif_forward_30');
    expect(b.length, lessThanOrEqualTo(5), reason: 'older Android shows at most 5');
  });

  test('Android 13+ shows the first two extra buttons: back and forward come before Stop', () {
    final extras = MicbolAudioHandler.notificationButtons(playing: true)
        .where((c) => const {MediaAction.rewind, MediaAction.fastForward, MediaAction.stop}.contains(c.action));
    expect(extras.take(2).map((c) => c.action), [MediaAction.rewind, MediaAction.fastForward]);
  });

  test('paused: Stop takes the place of forward, so the notification can be closed', () {
    final b = MicbolAudioHandler.notificationButtons(playing: false);
    expect(b.map((c) => c.action), [
      MediaAction.rewind,
      MediaAction.skipToPrevious,
      MediaAction.play,
      MediaAction.skipToNext,
      MediaAction.stop,
    ]);
  });

  test('a video skips 10 s both ways: the forward icon says 10', () {
    final b = MicbolAudioHandler.notificationButtons(playing: true, forwardSeconds: 10);
    expect(b.last.androidIcon, 'drawable/ic_notif_forward_10');
  });

  test('a playing song shows these buttons, with previous/pause/next in the small view', () {
    final handler = MicbolAudioHandler();
    handler.show(
      item: const QueueItem(uri: 'content://media/1', title: 'Talk', durationMs: 60000),
      playing: true,
      buffering: false,
      position: Duration.zero,
      duration: const Duration(minutes: 1),
      speed: 1,
    );
    final state = handler.playbackState.value;
    expect(state.controls, MicbolAudioHandler.notificationButtons(playing: true));
    expect(state.androidCompactActionIndices!.map((i) => state.controls[i].action), [
      MediaAction.skipToPrevious,
      MediaAction.pause,
      MediaAction.skipToNext,
    ]);
  });
}
