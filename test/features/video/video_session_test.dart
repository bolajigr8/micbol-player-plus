import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/player/services/audio_focus.dart';
import 'package:micbol_player/features/video/providers/video_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';
import '../../helpers/fake_video.dart';

Future<(ProviderContainer, FakeVideoEngine, FakeFocus)> _setUp() async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final video = FakeVideoEngine();
  final focus = FakeFocus();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      appDatabaseProvider.overrideWith((ref) {
        final db = testDatabase();
        ref.onDispose(db.close);
        return db;
      }),
      ...playerOverrides(engine: FakeEngine(), video: video, focus: focus),
    ],
  );
  addTearDown(container.dispose);
  return (container, video, focus);
}

void main() {
  test('closing the old screen while a new video opens does not stop the new one', () async {
    final (c, video, _) = await _setUp();
    final session = c.read(videoSessionProvider.notifier);
    await session.start([clip('A')], 0);

    final closing = session.close(); // the old screen closes (not waited for)…
    final opening = session.start([clip('B')], 0); // …while the next video opens at once
    await Future.wait([closing, opening]);

    expect(video.opened.last.title, 'B');
    expect(video.stopped, isFalse);
    expect(c.read(videoSessionProvider).active, isTrue);
    expect(c.read(videoSessionProvider).current?.title, 'B');
  });

  test('a phone call pauses the video; it continues after the call; unplugged headphones only pause', () async {
    final (c, video, focus) = await _setUp();
    final session = c.read(videoSessionProvider.notifier);
    await session.start([clip('A')], 0);
    expect(video.isPlaying, isTrue);

    focus.controller.add(FocusEvent.pause);
    await pumpEventQueue();
    expect(video.isPlaying, isFalse);
    focus.controller.add(FocusEvent.resume);
    await pumpEventQueue();
    expect(video.isPlaying, isTrue);

    focus.controller.add(FocusEvent.noisy);
    await pumpEventQueue();
    expect(video.isPlaying, isFalse);
    focus.controller.add(FocusEvent.resume);
    await pumpEventQueue();
    expect(video.isPlaying, isFalse, reason: 'after unplugging, nothing starts by itself');
  });

  test('previous: after 3 s goes back to the start; next does nothing on the last video', () async {
    final (c, video, _) = await _setUp();
    final session = c.read(videoSessionProvider.notifier);
    await session.start([clip('A'), clip('B')], 1);
    video.positionNow = const Duration(seconds: 20);
    await session.previous();
    expect(video.calls.last, 'seek 0');
    expect(video.opened.length, 1);
    await session.next();
    expect(video.opened.length, 1);
  });
}
