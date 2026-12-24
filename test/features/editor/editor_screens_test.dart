import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/app/app.dart';
import 'package:micbol_player/constants/app_strings.dart';
import 'package:micbol_player/core/platform/file_picker_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/platform/ringtone_channel.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/editor/data/editor_services.dart';
import 'package:micbol_player/features/editor/providers/editor_controller.dart';
import 'package:micbol_player/features/editor/screens/editor_screen.dart';
import 'package:micbol_player/features/editor/screens/save_screen.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/shell/app_tab_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_editor.dart';
import '../../helpers/fake_library.dart';
import '../../helpers/fake_player.dart';

class _App {
  _App(this.container, this.picker, this.player, this.maker, this.share, this.ringtone);

  final ProviderContainer container;
  final FakeMediaPicker picker;
  final FakeEditorPlayer player;
  final FakeClipMaker maker;
  final FakeShare share;
  final FakeRingtone ringtone;
}

const _talk = PickedMedia(uri: 'content://media/talk', name: 'Sunday talk.mp3', durationMs: 600000);

/// The 2:42:09 video of phone test round 4.
const _longVideo = PickedMedia(uri: 'content://media/long', name: 'Long service.mp4', durationMs: 9729000);

Future<_App> _pump(WidgetTester tester, {PickedMedia media = _talk}) async {
  SharedPreferences.setMockInitialValues({});
  final sp = await SharedPreferences.getInstance();
  final picker = FakeMediaPicker()..next = [media];
  final player = FakeEditorPlayer();
  final maker = FakeClipMaker();
  final share = FakeShare();
  final ringtone = FakeRingtone();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      ...libraryOverrides(
        permissions: FakeMediaPermissions(audio: LibraryAccess.granted),
        channel: FakeMediaLibraryChannel(audio: [row(1, 'Alpha', artist: 'Ade')]),
      ),
      ...playerOverrides(engine: FakeEngine()),
      ...editorOverrides(waves: FakeWaveformSource(), player: player, maker: maker, share: share, ringtone: ringtone),
      filePickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MicbolApp()));
  await tester.pumpAndSettle();
  return _App(container, picker, player, maker, share, ringtone);
}

Future<void> _openTab(WidgetTester tester, String tab) async {
  await tester.tap(find.descendant(of: find.byType(AppTabBar), matching: find.text(tab)));
  await tester.pumpAndSettle();
}

Future<void> _openTalk(WidgetTester tester) async {
  await _openTab(tester, AppStrings.tabCut);
  await tester.tap(find.text(AppStrings.chooseFileToCut));
  await tester.pumpAndSettle();
  await tester.tap(find.text(AppStrings.otherFiles));
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  final button = find.descendant(
    of: find.byType(SaveScreen),
    matching: find.widgetWithText(FilledButton, AppStrings.save),
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.tap(find.widgetWithText(TextField, label));
  await tester.pump();
  await tester.enterText(find.widgetWithText(TextField, label), text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Cut tab → choose a file → type Start/End → Keep → Save → Saved → share → My edits', (tester) async {
    final app = await _pump(tester);
    await _openTalk(tester);
    expect(find.byType(EditorScreen), findsOneWidget);
    expect(find.text(AppStrings.editorTitle), findsOneWidget);
    expect(find.textContaining('Sunday talk · 10:00'), findsOneWidget);

    await _type(tester, AppStrings.startTypeTime, '0100'); // fills 01:00
    expect(find.text(AppStrings.jumpedTo('1:00.0')), findsOneWidget);
    await _type(tester, AppStrings.endTypeTime, '3.00'); // a dot closes the minutes: 03:00
    expect(find.textContaining('2:00.0', findRichText: true), findsOneWidget); // the length

    await tester.tap(find.text(AppStrings.keepThisPart));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.keptPart('2:00.0')), findsOneWidget);
    expect(find.textContaining('Sunday talk · 2:00'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
    await tester.pumpAndSettle();
    expect(find.byType(SaveScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Sunday talk (part)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(AppStrings.fitWhatsappStatus),
      100,
      scrollable: find.descendant(of: find.byType(SaveScreen), matching: find.byType(Scrollable)).first,
    );
    expect(find.text(AppStrings.fitWhatsappStatus), findsOneWidget); // 2 minutes is longer than a Status
    await tester.tap(find.text(AppStrings.qualityNormal));
    await tester.pumpAndSettle();
    await _tapSave(tester);
    expect(find.text(AppStrings.saving), findsOneWidget);
    expect(app.maker.lastQuality?.kbps, 128);
    expect(app.maker.lastParts!.single.start, const Duration(minutes: 1));

    app.maker.events.add(const MakeProgress(0.5));
    await tester.pump();
    expect(find.text('50%'), findsOneWidget);
    app.maker.events.add(
      const MakeDone(uri: 'content://saved/1', inMusic: true, duration: Duration(minutes: 2), sizeBytes: 1920000),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.shareToWhatsapp), findsOneWidget);
    expect(find.textContaining('Sunday talk (part) · 2:00'), findsOneWidget);

    await tester.tap(find.text(AppStrings.shareToWhatsapp));
    await tester.pumpAndSettle();
    expect(app.share.shared.single, ('content://saved/1', true));

    await tester.tap(find.text(AppStrings.done));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsNothing);
    expect(find.text(AppStrings.myEdits), findsOneWidget);
    expect(find.text('Sunday talk (part)'), findsOneWidget);
  });

  testWidgets('leaving with changes asks first; Stay keeps the editor open', (tester) async {
    await _pump(tester);
    await _openTalk(tester);
    await _type(tester, AppStrings.startTypeTime, '30');
    await tester.tap(find.text(AppStrings.cutThisOut));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(AppStrings.undo));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.undone), findsOneWidget);

    await tester.tap(find.byTooltip(AppStrings.redo));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.leaveEditorTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.stay));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.leave));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsNothing);
  });

  testWidgets('a full phone gets a clear message and can try again', (tester) async {
    final app = await _pump(tester);
    await _openTalk(tester);
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
    await tester.pumpAndSettle();
    await _tapSave(tester);
    app.maker.events.add(const MakeFailed(MakeProblem.storageFull));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.storageFull), findsOneWidget);
    await tester.tap(find.text(AppStrings.tryAgain));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.sizeAndQuality), findsOneWidget);
  });

  testWidgets('fade sheet sets fades and volume', (tester) async {
    await _pump(tester);
    await _openTalk(tester);
    await tester.tap(find.text(AppStrings.fade));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '3 s').first);
    await tester.tap(find.widgetWithText(ChoiceChip, '150%'));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.volumeNote), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.done));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.fadesSet), findsOneWidget);
  });

  testWidgets('song ⋮ → Cut opens the editor with that song', (tester) async {
    await _pump(tester);
    await _openTab(tester, AppStrings.tabMusic);
    await tester.longPress(find.text('Alpha').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, AppStrings.cut));
    await tester.pumpAndSettle();
    expect(find.byType(EditorScreen), findsOneWidget);
    expect(find.textContaining('Alpha ·'), findsOneWidget);
  });

  testWidgets('editor and save screen fit a small phone (320 x 640) with big text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pump(tester);
    await _openTalk(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(AppStrings.keepThisPart), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(AppStrings.endHere),
      100,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Saved → Set as ringtone: explains, opens the phone setting, sets it when back', (tester) async {
    final app = await _pump(tester);
    await _openTalk(tester);
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.save));
    await tester.pumpAndSettle();
    await _tapSave(tester);
    app.maker.events.add(
      const MakeDone(uri: 'content://saved/9', inMusic: true, duration: Duration(minutes: 10), sizeBytes: 1),
    );
    await tester.pumpAndSettle();

    final button = find.text(AppStrings.setAsRingtone);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.phoneRingtone));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.ringtoneAllowTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.openSettings));
    await tester.pumpAndSettle();
    expect(app.ringtone.opened, 1);
    // The person switches it on and comes back to the app.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(app.ringtone.set_.single, ('content://saved/9', RingtoneKind.ringtone));
    expect(find.text(AppStrings.ringtoneDone), findsOneWidget);
  });

  TextField box(WidgetTester tester, String label) => tester.widget<TextField>(find.widgetWithText(TextField, label));

  testWidgets('2:42:09 file: Start fills from the left, nothing moves until Done (round 4)', (tester) async {
    final app = await _pump(tester, media: _longVideo);
    await _openTalk(tester);
    final start = find.widgetWithText(TextField, AppStrings.startTypeTime);
    await tester.tap(start);
    await tester.pump();
    expect(box(tester, AppStrings.startTypeTime).controller!.text, '0:00:00', reason: 'on focus: the time in slots');
    final seeksBefore = app.player.calls.where((c) => c == 'seek').length;
    final partsBefore = app.player.parts.length;

    for (final (typed, shown) in [('2', '2:__:__'), ('20', '2:0_:__'), ('203', '2:03:__'), ('20315', '2:03:15')]) {
      await tester.enterText(start, typed);
      await tester.pump();
      expect(box(tester, AppStrings.startTypeTime).controller!.text, shown, reason: 'typed $typed');
      final c = box(tester, AppStrings.startTypeTime).controller!;
      expect(c.selection.baseOffset, c.text.lastIndexOf(RegExp(r'\d')) + 1, reason: 'cursor after $typed');
    }
    final view = app.container.read(editorProvider);
    expect(view.selStart, Duration.zero, reason: 'the line does not move while typing');
    expect(app.player.calls.where((c) => c == 'seek').length, seeksBefore, reason: 'no jumping while typing');
    expect(app.player.parts.length, partsBefore, reason: 'nothing plays while typing');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(app.container.read(editorProvider).selStart, const Duration(hours: 2, minutes: 3, seconds: 15));
  });

  testWidgets('2:42:09 file: a Start past the end or after End never breaks the selection', (tester) async {
    final app = await _pump(tester, media: _longVideo);
    await _openTalk(tester);
    await _type(tester, AppStrings.endTypeTime, '10000'); // 1:00:00
    await _type(tester, AppStrings.startTypeTime, '9'); // 9:00:00 — longer than the file
    var view = app.container.read(editorProvider);
    expect(view.selStart, lessThan(view.selEnd));
    expect(view.selEnd, lessThanOrEqualTo(const Duration(milliseconds: 9729000)));
    await _type(tester, AppStrings.startTypeTime, '13000'); // 1:30:00, after End
    view = app.container.read(editorProvider);
    expect(view.selStart, lessThan(view.selEnd));
    await _type(tester, AppStrings.endTypeTime, ''); // emptied
    view = app.container.read(editorProvider);
    expect(view.selStart, lessThan(view.selEnd));
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, scale) in [
    ('small phone upright', const Size(320, 640), 1.3),
    ('phone sideways', const Size(800, 360), 1.0),
    ('small phone sideways, big text', const Size(640, 320), 1.3),
    ('tablet sideways', const Size(1280, 800), 1.0),
    ('tablet upright', const Size(800, 1280), 1.0),
  ]) {
    testWidgets('the editor fits: $name (round 4)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, media: _longVideo);
      await _openTalk(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(EditorScreen), findsOneWidget);
      for (final text in [AppStrings.keepThisPart, AppStrings.endHere]) {
        final target = find.text(text);
        final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first;
        if (target.evaluate().isEmpty) await tester.scrollUntilVisible(target, 100, scrollable: list);
        expect(target, findsOneWidget, reason: '$name: $text can be reached');
      }
      expect(tester.takeException(), isNull);
    });
  }
}
