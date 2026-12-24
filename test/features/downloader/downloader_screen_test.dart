import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/downloader/data/downloader_channel.dart';
import 'package:micbol_player/features/downloader/providers/downloader_controller.dart';
import 'package:micbol_player/features/downloader/screens/downloader_screen.dart';
import 'package:micbol_player/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_downloader.dart';
import '../../helpers/fake_editor.dart';

Future<FakeDownloaderChannel> _pump(
  WidgetTester tester, {
  String? shared,
  ThemeMode mode = ThemeMode.light,
  FakeDownloaderChannel? channel,
}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final ch = channel ?? FakeDownloaderChannel();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        downloaderChannelProvider.overrideWithValue(ch),
        downloaderWaitProvider.overrideWithValue((_) async {}),
        saveWorkProvider.overrideWithValue(FakeSaveWork()),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        home: DownloaderScreen(shared: shared),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ch;
}

Future<void> _find(WidgetTester tester, String link) async {
  await tester.enterText(find.byType(TextField).first, link);
  await tester.pump();
  await tester.tap(find.text(AppStrings.dlFind));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('paste a link → Find → title, sizes, recommendation → Download → Saved in the list', (tester) async {
    final ch = FakeDownloaderChannel()..infoAnswers.add(fakeVideo());
    await _pump(tester, channel: ch);
    expect(find.text(AppStrings.dlEmpty), findsOneWidget);
    await _find(tester, 'https://youtu.be/abc123def45?si=x');
    expect(find.text('Sunday service'), findsWidgets);
    expect(find.textContaining('720p · 86 MB'), findsOneWidget, reason: 'sizes on the choices');
    expect(find.text(AppStrings.dlWhyWifi), findsOneWidget, reason: 'why this is recommended');
    final download = find.byKey(const Key('dl-download'));
    await tester.ensureVisible(download);
    await tester.pumpAndSettle();
    await tester.tap(download);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text(AppStrings.dlAdded), findsOneWidget);
    expect(find.text(AppStrings.dlDone), findsOneWidget);
    expect(find.text(AppStrings.dlPlay), findsOneWidget);
  });

  testWidgets('text without a link: a hint how to copy the link; Find stays off', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byType(TextField).first, 'just some words');
    await tester.pump();
    expect(find.text(AppStrings.dlNoLink), findsOneWidget);
    final find0 = tester.widget<FilledButton>(
      find.ancestor(of: find.text(AppStrings.dlFind), matching: find.byWidgetPredicate((w) => w is FilledButton)),
    );
    expect(find0.onPressed, isNull);
  });

  testWidgets('picked YouTube but pasted a Facebook link: the app says it switched', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'YouTube'));
    await tester.pump();
    expect(find.textContaining('Link looks like'), findsOneWidget, reason: 'an example link for the chosen site');
    await tester.enterText(find.byType(TextField).first, 'https://www.facebook.com/share/v/1Eji9GMumn/');
    await tester.pump();
    expect(find.text(AppStrings.dlSwitched('Facebook')), findsOneWidget);
  });

  testWidgets('a failure: plain words, Try again and Details with yt-dlp\'s own message', (tester) async {
    final ch = FakeDownloaderChannel()
      ..infoAnswers.add(const DownloaderError('failed', 'ERROR: [Instagram] x: login required. Use --cookies'));
    await _pump(tester, channel: ch);
    await _find(tester, 'https://www.instagram.com/p/abc/');
    expect(find.text(AppStrings.dlErrLogin), findsOneWidget);
    await tester.tap(find.text(AppStrings.dlDetails));
    await tester.pumpAndSettle();
    expect(find.textContaining('login required'), findsOneWidget);
  });

  testWidgets('Advanced: the command is shown; a refused option turns Download off', (tester) async {
    final ch = FakeDownloaderChannel()..infoAnswers.add(fakeVideo());
    await _pump(tester, channel: ch);
    await _find(tester, 'https://youtu.be/abc');
    final advanced = find.text(AppStrings.dlAdvanced);
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(tester.widget<SelectableText>(find.byKey(const Key('dl-command'))).data, startsWith('yt-dlp '));
    final extra = find.widgetWithText(TextField, AppStrings.dlExtra);
    await tester.enterText(extra, '--exec "rm x"');
    await tester.pump();
    expect(find.text(AppStrings.dlRefused(['--exec'])), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('dl-download'))).onPressed, isNull);
    await tester.enterText(extra, '--embed-chapters');
    await tester.pump();
    expect(
      tester.widget<SelectableText>(find.byKey(const Key('dl-command'))).data,
      contains('--embed-chapters'),
      reason: 'the command shows the extra option',
    );
    expect(tester.widget<ButtonStyleButton>(find.byKey(const Key('dl-download'))).onPressed, isNotNull);
  });

  testWidgets('a list: count, "Which ones" with a check of the numbers', (tester) async {
    final ch = FakeDownloaderChannel()..infoAnswers.add(fakeList(12));
    await _pump(tester, channel: ch);
    await _find(tester, 'https://www.youtube.com/playlist?list=PL1');
    expect(find.textContaining(AppStrings.dlListInfo(12)), findsOneWidget);
    final items = find.widgetWithText(TextField, AppStrings.dlItems);
    await tester.ensureVisible(items);
    await tester.pumpAndSettle();
    await tester.enterText(items, '5-2');
    await tester.pump();
    expect(find.text('The first number must be the smaller one'), findsOneWidget);
  });

  testWidgets('shared from another app: read at once', (tester) async {
    final ch = FakeDownloaderChannel()..infoAnswers.add(fakeVideo(title: 'Shared clip', duration: 40));
    await _pump(tester, channel: ch, shared: 'look https://vm.tiktok.com/ZMabc/');
    expect(find.text('Shared clip'), findsOneWidget);
    expect(find.text(AppStrings.dlWhyShort), findsOneWidget);
  });

  testWidgets('a long talk: sound only recommended, with its sizes', (tester) async {
    final ch = FakeDownloaderChannel()..infoAnswers.add(fakeVideo(duration: 7200));
    await _pump(tester, channel: ch);
    await _find(tester, 'https://youtu.be/sermon');
    expect(find.text(AppStrings.dlWhyLongTalk), findsOneWidget);
    expect(find.text(AppStrings.dlSoundFormat), findsOneWidget);
  });

  testWidgets('menu → About: free software (GPL-3.0) and where the source code is', (tester) async {
    await _pump(tester);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.dlAboutTitle));
    await tester.pumpAndSettle();
    expect(find.textContaining('GPL-3.0'), findsOneWidget);
    expect(find.textContaining('github.com/bolajigr8/micbol-player-plus'), findsOneWidget);
  });

  for (final (name, size, scale, mode) in [
    ('small phone, big text', const Size(320, 640), 1.3, ThemeMode.light),
    ('dark, normal phone', const Size(392, 850), 1.0, ThemeMode.dark),
    ('sideways', const Size(850, 392), 1.0, ThemeMode.light),
  ]) {
    testWidgets('fits: $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final ch = FakeDownloaderChannel()
        ..infoAnswers.add(fakeVideo(title: 'A very long title of a Sunday teaching that goes on and on and on'));
      await _pump(tester, channel: ch, mode: mode);
      await _find(tester, 'https://www.youtube.com/watch?v=abc&list=PL1');
      expect(tester.takeException(), isNull);
      final more = find.text(AppStrings.dlMore);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
