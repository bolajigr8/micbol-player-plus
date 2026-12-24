import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/incoming_channel.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/screens/editor_screen.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/open_with/incoming_listener.dart';
import 'package:micbol_player/features/player/screens/now_playing_screen.dart';
import 'package:micbol_player/features/video/screens/video_player_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_editor.dart';
import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';
import '../../helpers/fake_video.dart';

class _App {
  _App(this.incoming, this.engine, this.video);

  final StreamController<IncomingBatch> incoming;
  final FakeEngine engine;
  final FakeVideoEngine video;
}

Future<_App> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final incoming = StreamController<IncomingBatch>.broadcast();
  addTearDown(incoming.close);
  final engine = FakeEngine();
  final video = FakeVideoEngine();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(audio: [row(1, 'Alpha')]),
      ),
      ...playerOverrides(engine: engine, video: video),
      ...editorOverrides(waves: FakeWaveformSource(), player: FakeEditorPlayer()),
      incomingBatchesProvider.overrideWithValue(incoming.stream),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(incoming, engine, video);
}

const _note = PickedMedia(uri: 'content://whatsapp/note', name: 'PTT-2026.opus', durationMs: 42000);
const _film = PickedMedia(uri: 'content://files/film', name: 'Film.mp4', durationMs: 5400000, hasVideo: true);

void main() {
  test('a shared video whose picture the phone could not read is still a video (file type)', () {
    final batch = IncomingBatch.fromMap({
      'action': 'send',
      'files': [
        {'uri': 'content://x', 'name': 'clip.mp4', 'mimeType': 'video/mp4', 'hasVideo': false},
        {'uri': 'content://y', 'name': 'song.mp3', 'mimeType': 'audio/mpeg'},
      ],
    });
    expect(batch.shared, isTrue);
    expect([for (final f in batch.files) f.hasVideo], [true, false]);
  });

  testWidgets('Open with a sound: plays at once, Now playing opens', (tester) async {
    final app = await _pump(tester);
    app.incoming.add(const IncomingBatch(shared: false, files: [_note]));
    await tester.pumpAndSettle();
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(app.engine.loaded?.title, 'PTT-2026');
  });

  testWidgets('Open with a video: the video screen opens', (tester) async {
    final app = await _pump(tester);
    app.incoming.add(const IncomingBatch(shared: false, files: [_film]));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(app.video.opened.last.title, 'Film');
  });

  testWidgets('Share to (WhatsApp voice note): asks Play or Cut; Cut opens the editor', (tester) async {
    final app = await _pump(tester);
    app.incoming.add(const IncomingBatch(shared: true, files: [_note]));
    await tester.pumpAndSettle();
    expect(find.text('PTT-2026'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, AppStrings.cut));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsOneWidget);
    expect(find.textContaining('PTT-2026 ·'), findsOneWidget);
  });

  testWidgets('Share to: Play plays it; backing out of the question does nothing', (tester) async {
    final app = await _pump(tester);
    app.incoming.add(const IncomingBatch(shared: true, files: [_note]));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // outside the sheet
    await tester.pumpAndSettle();
    expect(app.engine.loaded, isNull);
    app.incoming.add(const IncomingBatch(shared: true, files: [_note]));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, AppStrings.play));
    await tester.pumpAndSettle();
    expect(app.engine.loaded?.title, 'PTT-2026');
  });

  testWidgets('a hand-over the phone could not read gives a kind message', (tester) async {
    final app = await _pump(tester);
    app.incoming.add(const IncomingBatch(shared: false, files: []));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.incomingFailed), findsOneWidget);
  });
}
