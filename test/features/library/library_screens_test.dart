import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/media/media_entry.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/library/data/library_rules.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/library/providers/library_providers.dart';
import 'package:micbol_player/features/player/widgets/mini_player.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:micbol_player/features/video/screens/video_player_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';
import '../../helpers/fake_video.dart';

class _App {
  _App(this.container, this.permissions, this.channel, this.engine, this.video);

  final ProviderContainer container;
  final FakeMediaPermissions permissions;
  final FakeMediaLibraryChannel channel;
  final FakeEngine engine;
  final FakeVideoEngine video;
}

final _songs = [
  row(1, 'Zebra dance', artist: 'Ade', album: 'Live', albumId: 1, folder: 'Music/', durationMs: 240000),
  row(2, 'apple song', artist: 'Bola', folder: 'Download/', durationMs: 60000, dateAddedSec: 1700000500),
  row(3, 'Morning prayer', folder: 'Recordings/', durationMs: 3600000),
  row(4, 'ding', folder: 'Notifications/', durationMs: 3000), // short → hidden
  row(5, 'PTT-2024', folder: 'WhatsApp/Media/WhatsApp Voice Notes/202401/'), // voice note → hidden
];

final _videos = [
  row(10, 'Wedding', kind: 'video', folder: 'DCIM/Camera/', durationMs: 600000),
  row(11, 'Funny clip', kind: 'video', folder: 'WhatsApp/Media/WhatsApp Video/', durationMs: 45000),
];

Future<_App> _pump(
  WidgetTester tester, {
  LibraryAccess audio = LibraryAccess.needsAsk,
  LibraryAccess video = LibraryAccess.needsAsk,
  LibraryAccess onRequest = LibraryAccess.granted,
}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final permissions = FakeMediaPermissions(audio: audio, video: video, onRequest: onRequest);
  final channel = FakeMediaLibraryChannel(audio: [..._songs], video: [..._videos]);
  final engine = FakeEngine();
  final videoEngine = FakeVideoEngine();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(permissions: permissions, channel: channel),
      ...playerOverrides(engine: engine, video: videoEngine),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, permissions, channel, engine, videoEngine);
}

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(tab)));
  await tester.pumpAndSettle();
}

List<String> _visibleTitles(WidgetTester tester, List<String> candidates) {
  final found = [
    for (final t in candidates)
      if (find.text(t).evaluate().isNotEmpty) (t, tester.getTopLeft(find.text(t).first).dy),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final f in found) f.$1];
}

void main() {
  testWidgets('Music explains first, asks only on "Allow access", then lists songs (hidden ones left out)', (
    tester,
  ) async {
    final app = await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);

    expect(find.text(AppStrings.musicAccessTitle), findsOneWidget);
    expect(find.text(AppStrings.openOneFile), findsOneWidget);
    expect(app.permissions.calls, isEmpty, reason: 'never asks before the person taps');
    expect(app.channel.scans, 0);

    await tester.tap(find.text(AppStrings.allowAccess));
    await tester.pumpAndSettle();

    expect(app.permissions.calls, ['request:audio']);
    expect(find.text(AppStrings.tabSongs), findsOneWidget);
    expect(find.text(AppStrings.songCount(3)), findsOneWidget);
    expect(_visibleTitles(tester, ['apple song', 'Morning prayer', 'Zebra dance']), [
      'apple song',
      'Morning prayer',
      'Zebra dance',
    ]);
    expect(find.text('ding'), findsNothing);
    expect(find.text('PTT-2024'), findsNothing);
    expect(find.text('Ade · 4:00'), findsOneWidget);
  });

  testWidgets('"Don\'t allow" twice → access off message with Open phone settings', (tester) async {
    final app = await _pump(tester, onRequest: LibraryAccess.blocked);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text(AppStrings.allowAccess));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.accessOffTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.openPhoneSettings));
    await tester.pumpAndSettle();
    expect(app.permissions.calls.last, 'settings');
  });

  testWidgets('tapping a song plays it with the visible list as the queue; mini player appears', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text('Morning prayer'));
    await tester.pumpAndSettle();

    expect(app.engine.loaded?.title, 'Morning prayer');
    expect(app.engine.prepared?.title, 'Zebra dance', reason: 'next in the shown (sorted, filtered) list');
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.descendant(of: find.byType(MiniPlayer), matching: find.text('Morning prayer')), findsOneWidget);

    await tester.tap(find.byTooltip(AppStrings.pause));
    await tester.pumpAndSettle();
    expect(app.engine.isPlaying, isFalse);
  });

  testWidgets('a video tap opens the video player with the folder as the list', (tester) async {
    final app = await _pump(tester, video: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabVideos);
    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wedding'));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsOneWidget);
    expect(app.video.opened.single.title, 'Wedding');
    await tester.tap(find.byTooltip(AppStrings.back));
    await tester.pumpAndSettle();
    expect(find.byType(VideoPlayerScreen), findsNothing);
    expect(app.video.stopped, isTrue);
  });

  testWidgets('sort by length (longest first) is applied and remembered', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);

    await tester.tap(find.text(AppStrings.sortName));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.sortLength));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();

    expect(_visibleTitles(tester, ['apple song', 'Morning prayer', 'Zebra dance']), [
      'Morning prayer',
      'Zebra dance',
      'apple song',
    ]);
    final saved = app.container.read(storageServiceProvider).getString(StorageKey.musicSort);
    expect(saved, const SortOrder(SortField.duration, descending: true).encode());
  });

  testWidgets('Folders tab: open a folder; hide a folder with a long-press', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.text(AppStrings.tabFolders));
    await tester.pumpAndSettle();

    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Recordings'), findsOneWidget);
    expect(find.text('Notifications'), findsNothing, reason: 'its only file is short, so hidden');

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.text('apple song'), findsOneWidget);
    expect(find.text('Zebra dance'), findsNothing);
    expect(find.byType(AppTabBar), findsOneWidget, reason: 'the dock stays inside the Music tab');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Recordings'));
    await tester.pumpAndSettle();

    expect(find.text('Recordings'), findsNothing);
    expect(find.text(AppStrings.folderHidden), findsOneWidget);
    expect(app.container.read(librarySettingsProvider).rules.hiddenFolders, {'Recordings/'});
  });

  testWidgets('Albums and Artists tabs group the songs', (tester) async {
    await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);

    await tester.tap(find.text(AppStrings.tabAlbums));
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsOneWidget);
    expect(find.text(AppStrings.unknownAlbum), findsOneWidget);

    await tester.tap(find.text(AppStrings.tabArtists));
    await tester.pumpAndSettle();
    expect(find.text('Ade'), findsOneWidget);
    expect(find.text('Bola'), findsOneWidget);
    expect(find.text(AppStrings.unknownArtist), findsOneWidget);

    await tester.tap(find.text(AppStrings.tabPlaylists));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.noPlaylistsTitle), findsOneWidget);
  });

  testWidgets('search finds by artist and shows "Nothing found" otherwise', (tester) async {
    await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.tap(find.byTooltip(AppStrings.search));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'bola');
    await tester.pumpAndSettle();
    expect(find.text('apple song'), findsOneWidget);
    expect(find.text('Zebra dance'), findsNothing);

    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.searchNothing), findsOneWidget);
  });

  testWidgets('a new file on the phone shows up by itself', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    await _openTab(tester, AppStrings.tabMusic);
    expect(find.text('Brand new'), findsNothing);

    app.channel.audio.add(row(20, 'Brand new', durationMs: 200000));
    app.channel.changesController.add(null);
    await tester.pumpAndSettle();

    expect(find.text('Brand new'), findsOneWidget);
    expect(find.text(AppStrings.songCount(4)), findsOneWidget);
  });

  testWidgets('a failed read shows Try again, which reads again', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    app.channel.failWith = 'scan_failed';
    await app.container.read(appDatabaseProvider).replaceKind(MediaKind.audio, const []);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.readFailedTitle), findsOneWidget);
    app.channel.failWith = null;
    await tester.tap(find.text(AppStrings.tryAgain));
    await tester.pumpAndSettle();
    expect(find.text('Zebra dance'), findsOneWidget);
  });

  testWidgets('Videos: folders with counts; only-some-videos banner offers Choose more', (tester) async {
    final app = await _pump(tester, video: LibraryAccess.limited);
    await _openTab(tester, AppStrings.tabVideos);

    expect(find.text(AppStrings.limitedVideos), findsOneWidget);
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('WhatsApp Video'), findsOneWidget);

    await tester.tap(find.text(AppStrings.chooseMore));
    await tester.pumpAndSettle();
    expect(app.permissions.calls, ['request:video']);
    expect(find.text(AppStrings.limitedVideos), findsNothing);

    await tester.tap(find.text('Camera'));
    await tester.pumpAndSettle();
    expect(find.text('Wedding'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
  });

  testWidgets('Settings → Library: turning off "Hide short files" shows them again', (tester) async {
    final app = await _pump(tester, audio: LibraryAccess.granted);
    await tester.tap(find.byTooltip(AppStrings.moreOptions));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.settings));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text(AppStrings.hideShort), 100);
    await tester.tap(find.text(AppStrings.hideShort));
    await tester.pumpAndSettle();
    expect(app.container.read(storageServiceProvider).getBool(StorageKey.hideShortFiles), isFalse);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await _openTab(tester, AppStrings.tabMusic);
    expect(find.text('ding'), findsOneWidget);
  });
}
