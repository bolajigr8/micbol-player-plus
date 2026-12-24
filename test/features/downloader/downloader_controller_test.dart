import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/core/services/storage_service.dart';
import 'package:micbol_player/features/downloader/data/downloader_channel.dart';
import 'package:micbol_player/features/downloader/logic/advice.dart';
import 'package:micbol_player/features/downloader/logic/download_choice.dart';
import 'package:micbol_player/features/downloader/logic/failure.dart';
import 'package:micbol_player/features/downloader/logic/media_info.dart';
import 'package:micbol_player/features/downloader/providers/downloader_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_downloader.dart';
import '../../helpers/fake_editor.dart';

class _Setup {
  _Setup(this.container, this.channel, this.work, this.waits);

  final ProviderContainer container;
  final FakeDownloaderChannel channel;
  final FakeSaveWork work;
  final List<Duration> waits;

  DownloaderController get ctrl => container.read(downloaderProvider.notifier);
  DownloaderState get state => container.read(downloaderProvider);
}

Future<_Setup> _setup({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final channel = FakeDownloaderChannel();
  final work = FakeSaveWork();
  final waits = <Duration>[];
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(sp),
      downloaderChannelProvider.overrideWithValue(channel),
      downloaderWaitProvider.overrideWithValue((d) async => waits.add(d)),
      saveWorkProvider.overrideWithValue(work),
    ],
  );
  addTearDown(container.dispose);
  return _Setup(container, channel, work, waits);
}

/// Waits until the download list has no running job.
Future<void> _settle(_Setup s) async {
  for (var i = 0; i < 200 && s.state.jobs.any((j) => j.active); i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

String? _value(List<String> args, String option) {
  final i = args.indexOf(option);
  return i < 0 ? null : args[i + 1];
}

void main() {
  test('paste → read → recommendation → download → saved, notification and history', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    s.ctrl.setInput('Look https://youtu.be/abc123def45?si=track');
    expect(s.state.lookup.link?.url, 'https://youtu.be/abc123def45');
    await s.ctrl.lookup();
    final l = s.state.lookup;
    expect(l.phase, LookupPhase.ready);
    expect(l.info?.title, 'Sunday service');
    expect(l.choice.kind, SaveKind.video);
    expect(l.choice.quality, VideoQuality.p1080, reason: 'Wi-Fi, 10 minutes');
    expect(s.channel.updates, 1, reason: 'yt-dlp is updated once a day by itself');

    expect(s.ctrl.download(), isTrue);
    await _settle(s);
    final job = s.state.jobs.first;
    expect(job.status, JobStatus.done);
    expect(job.saved, hasLength(1));
    expect(s.work.calls.first, ('startFetch', 'Sunday service'));
    expect(s.work.calls.last, ('stop', 'saved'));
    expect(_value(s.channel.downloadCalls.single, '-S'), 'res:1080,vcodec:h264,acodec:aac');

    // History survives a restart.
    final sp = await SharedPreferences.getInstance();
    expect(sp.getStringList(StorageKey.downloadHistory.key), hasLength(1));
  });

  test('YouTube bot check while reading: other ways are tried by themselves, then it works', () async {
    final s = await _setup();
    const bot = DownloaderError('failed', "ERROR: [youtube] abc: Sign in to confirm you're not a bot.");
    s.channel.infoAnswers.addAll([bot, bot, fakeVideo()]);
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.ready);
    expect(s.channel.infoCalls, hasLength(3));
    expect(s.channel.infoCalls[0], isNot(contains('--extractor-args')));
    expect(_value(s.channel.infoCalls[1], '--extractor-args'), startsWith('youtube:player_client='));
    expect(
      _value(s.channel.infoCalls[2], '--extractor-args'),
      isNot(_value(s.channel.infoCalls[1], '--extractor-args')),
    );
  });

  test('an old yt-dlp ("please report this issue"): updated, then read again', () async {
    final s = await _setup(prefs: {StorageKey.downloaderUpdatedAt.key: DateTime.now().millisecondsSinceEpoch});
    s.channel.infoAnswers.addAll([
      const DownloaderError('failed', 'ERROR: [facebook] 1: Cannot parse data; please report this issue'),
      fakeVideo(),
    ]);
    s.ctrl.setInput('https://www.facebook.com/share/v/1Eji9GMumn/');
    await s.ctrl.lookup();
    expect(s.channel.updates, 1, reason: 'not by age (fresh), but because of the error');
    expect(s.state.lookup.phase, LookupPhase.ready);
  });

  test('a private video: one clear message, no endless tries; the details are kept', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(const DownloaderError('failed', 'WARNING: x\nERROR: [youtube] abc: Private video.'));
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.failed);
    expect(s.state.lookup.failure, FailureKind.private);
    expect(s.state.lookup.detail, 'ERROR: [youtube] abc: Private video.');
    expect(s.channel.infoCalls, hasLength(1));
  });

  test('network drops while reading: waits a little longer each time and goes on', () async {
    final s = await _setup();
    const net = DownloaderError('failed', 'ERROR: Unable to download webpage: timed out');
    s.channel.infoAnswers.addAll([net, net, fakeVideo()]);
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.ready);
    expect(s.waits, [const Duration(seconds: 5), const Duration(seconds: 10)]);
  });

  test('download fails with "format not available" → a simpler format → saved', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    s.channel.downloadAnswers.add(
      const DownloaderError('failed', 'ERROR: [youtube] abc: Requested format is not available.'),
    );
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    s.ctrl.download();
    await _settle(s);
    expect(s.state.jobs.first.status, JobStatus.done);
    expect(s.channel.downloadCalls, hasLength(2));
    expect(_value(s.channel.downloadCalls[1], '-f'), startsWith('b[acodec!=none]'));
  });

  test('a list: folder = list name, items, a broken item later → "partly", files kept', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeList(5));
    s.channel.downloadAnswers.add(
      const DownloaderError(
        'failed',
        'ERROR: [youtube] v3: Video unavailable. This video has been removed',
        files: [SavedDownload(uri: 'content://1', name: '001 Part 1 [v0].mp4', isAudio: false)],
      ),
    );
    s.ctrl.setInput('https://www.youtube.com/playlist?list=PL1');
    await s.ctrl.lookup();
    expect(s.state.lookup.info?.isList, isTrue);
    expect(s.state.lookup.choice.wholeList, isTrue);
    s.ctrl.setChoice(s.state.lookup.choice.copyWith(items: '1-3'));
    s.ctrl.download();
    await _settle(s);
    expect(s.channel.downloadFolders.single, 'Faith series');
    expect(_value(s.channel.downloadCalls.single, '-I'), '1:3');
    final job = s.state.jobs.first;
    expect(job.status, JobStatus.partly);
    expect(job.saved, hasLength(1));
  });

  test('progress of a list counts its items; Stop cancels and says so', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeList(4));
    s.channel.holdDownload = Completer<void>();
    s.ctrl.setInput('https://www.youtube.com/playlist?list=PL1');
    await s.ctrl.lookup();
    s.ctrl.download();
    for (var i = 0; i < 20 && s.channel.lastJobId == null; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    s.channel.emit(const DownloadProgress(progress: 0.5, item: 2, items: 4, speed: '1.2MiB/s', eta: 30));
    await Future<void>.delayed(Duration.zero);
    final running = s.state.jobs.first;
    expect(running.progress, closeTo(0.375, 0.001), reason: '(1 + 0.5) / 4');
    expect(running.speed, '1.2MiB/s');
    expect(s.work.calls.where((c) => c.$1 == 'progress').last.$2, '37');
    await s.ctrl.cancel(running.id);
    await _settle(s);
    expect(s.state.jobs.first.status, JobStatus.cancelled);
    expect(s.work.calls.last, ('stop', 'cancelled'));
  });

  test('one download at a time: the second waits, then runs', () async {
    final s = await _setup();
    s.channel.infoAnswers.addAll([fakeVideo(title: 'One'), fakeVideo(title: 'Two')]);
    s.channel.holdDownload = Completer<void>();
    s.ctrl.setInput('https://youtu.be/one');
    await s.ctrl.lookup();
    s.ctrl.download();
    s.ctrl.setInput('https://youtu.be/two');
    await s.ctrl.lookup();
    s.ctrl.download();
    await Future<void>.delayed(Duration.zero);
    expect(s.state.jobs.map((j) => j.status), [JobStatus.queued, JobStatus.running]);
    s.channel.holdDownload!.complete();
    s.channel.holdDownload = null;
    await _settle(s);
    expect(s.state.jobs.map((j) => j.status), [JobStatus.done, JobStatus.done]);
    expect(s.channel.downloadCalls, hasLength(2));
  });

  test('live, upcoming, bad items or refused extra options: no download', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo(live: 'is_live'));
    s.ctrl.setInput('https://youtu.be/live');
    await s.ctrl.lookup();
    expect(s.state.lookup.info?.live, LiveState.live);
    expect(s.ctrl.download(), isFalse);

    s.channel.infoAnswers.add(fakeVideo());
    s.ctrl.setInput('https://youtu.be/ok');
    await s.ctrl.lookup();
    s.ctrl.setChoice(s.state.lookup.choice.copyWith(extra: '--exec "rm x"'));
    expect(s.ctrl.download(), isFalse);
    s.ctrl.setChoice(s.state.lookup.choice.copyWith(extra: '--embed-chapters'));
    expect(s.ctrl.download(), isTrue);
    await _settle(s);
    expect(s.channel.downloadCalls.single, contains('--embed-chapters'));
  });

  test('the person\'s own settings are remembered for the next video', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    s.ctrl.setInput('https://youtu.be/a');
    await s.ctrl.lookup();
    s.ctrl.setChoice(
      s.state.lookup.choice.copyWith(audioFormat: AudioFormat.mp3, speedLimitKb: 300, phoneFriendly: false),
    );
    final again = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(await SharedPreferences.getInstance()),
        downloaderChannelProvider.overrideWithValue(s.channel),
      ],
    );
    addTearDown(again.dispose);
    final c = again.read(downloaderProvider).lookup.choice;
    expect(c.audioFormat, AudioFormat.mp3);
    expect(c.speedLimitKb, 300);
    expect(c.phoneFriendly, isFalse);
  });

  test('a newer link while reading the old one: only the newer one is shown', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo(title: 'New'));
    s.ctrl.setInput('https://youtu.be/old');
    final first = s.ctrl.lookup();
    s.ctrl.setInput('https://youtu.be/new');
    final second = s.ctrl.lookup();
    await Future.wait([first, second]);
    expect(s.channel.infoCalls, hasLength(1), reason: 'the old link is not read any more');
    expect(s.channel.infoCalls.single.last, 'https://youtu.be/new');
    expect(s.state.lookup.info?.title, 'New');
    expect(s.state.lookup.link?.url, 'https://youtu.be/new');
  });

  test('try again from the list and remove; storage full is explained', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    s.channel.downloadAnswers.add(const DownloaderError('storage_full', 'No space left on device'));
    s.ctrl.setInput('https://youtu.be/a');
    await s.ctrl.lookup();
    s.ctrl.download();
    await _settle(s);
    final failed = s.state.jobs.first;
    expect(failed.status, JobStatus.failed);
    expect(failed.failure, FailureKind.storageFull);
    expect(s.work.calls.last, ('stop', 'failed'));
    s.ctrl.retry(failed.id);
    await _settle(s);
    expect(s.state.jobs, hasLength(1));
    expect(s.state.jobs.first.status, JobStatus.done);
    s.ctrl.remove(s.state.jobs.first.id);
    expect(s.state.jobs, isEmpty);
  });

  test('a shared text opens and reads at once', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    await s.ctrl.openShared('Check this out https://vm.tiktok.com/ZMabc/');
    expect(s.state.lookup.link?.site.name, 'TikTok');
    expect(s.state.lookup.phase, LookupPhase.ready);
  });

  test('Update now: tells whether a newer one came', () async {
    final s = await _setup();
    await s.ctrl.updateNow();
    expect(s.state.updateResult, isTrue);
    expect(s.state.version, '2026.12.12');
  });

  test('a phone with 16 KB memory pages (ffmpeg can\'t run): one ready-made file, no MP3, no part', () async {
    final s = await _setup();
    s.channel.page = 16384;
    s.channel.infoAnswers.add(fakeVideo(duration: 3600));
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.noTools, isTrue);
    s.ctrl.setChoice(
      s.state.lookup.choice.copyWith(
        kind: SaveKind.audio,
        audioFormat: AudioFormat.mp3,
        from: () => const Duration(minutes: 1),
        to: () => const Duration(minutes: 2),
      ),
    );
    expect(s.ctrl.download(), isTrue);
    await _settle(s);
    final args = s.channel.downloadCalls.single;
    expect(args, isNot(contains('-x')));
    expect(args, isNot(contains('--download-sections')));
    expect(args, isNot(contains('--embed-metadata')));
    expect(args, containsAllInOrder(['--fixup', 'never']));
    expect(_value(args, '-f'), 'ba[acodec^=mp4a]/ba/b');
    expect(s.state.jobs.single.choice.audioFormat, AudioFormat.original, reason: 'the list says what was saved');
    expect(s.state.jobs.single.status, JobStatus.done);
  });

  test('a normal phone (4 KB pages): converting and cutting stay on', () async {
    final s = await _setup();
    s.channel.infoAnswers.add(fakeVideo());
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.noTools, isFalse);
    s.ctrl.setChoice(s.state.lookup.choice.copyWith(kind: SaveKind.audio, audioFormat: AudioFormat.mp3));
    s.ctrl.download();
    await _settle(s);
    expect(s.channel.downloadCalls.single, contains('-x'));
  });

  test('"no internet" at the start but the link was read: no "No internet" reason (Wi-Fi was reconnecting)', () async {
    final s = await _setup();
    s.channel.net = Network.none;
    s.channel.infoAnswers.add(fakeVideo());
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.ready);
    expect(s.state.lookup.advice!.reasons, isNot(contains(AdviceReason.offline)));
    expect(s.state.lookup.network, Network.unknown);
  });

  test('automatic update fails (no internet): reading goes on, and the next link does not try again at once', () async {
    final s = await _setup();
    s.channel.updateAnswers.addAll([const DownloaderError('failed', 'Unable to resolve host github.com')]);
    s.channel.infoAnswers.addAll([fakeVideo(), fakeVideo()]);
    s.ctrl.setInput('https://youtu.be/abc');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.ready);
    expect(s.channel.updates, 1);
    s.ctrl.setInput('https://youtu.be/def');
    await s.ctrl.lookup();
    expect(s.state.lookup.phase, LookupPhase.ready);
    expect(s.channel.updates, 1, reason: 'next try in an hour');
  });
}
