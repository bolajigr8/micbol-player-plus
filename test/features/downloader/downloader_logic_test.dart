import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/downloader/logic/advice.dart';
import 'package:micbol_player/features/downloader/logic/command_builder.dart';
import 'package:micbol_player/features/downloader/logic/download_choice.dart';
import 'package:micbol_player/features/downloader/logic/failure.dart';
import 'package:micbol_player/features/downloader/logic/media_info.dart';
import 'package:micbol_player/features/downloader/logic/sites.dart';

/// The value after [option] in [args].
String? valueOf(List<String> args, String option) {
  final i = args.indexOf(option);
  return i < 0 || i + 1 >= args.length ? null : args[i + 1];
}

FoundLink link(String url) => readLink(url)!;

/// A YouTube-like video: 1080p/720p/480p in H.264 and VP9, an AAC and an Opus sound.
Map<String, Object?> videoJson({double duration = 600, String live = 'not_live'}) => {
  'id': 'abc123def45',
  'title': 'Sunday service — faith that works',
  'uploader': 'Grace Church',
  'duration': duration,
  'thumbnail': 'https://i.ytimg.com/vi/abc/hq.jpg',
  'extractor_key': 'Youtube',
  'live_status': live,
  'formats': [
    {'format_id': '140', 'ext': 'm4a', 'vcodec': 'none', 'acodec': 'mp4a.40.2', 'abr': 129.5, 'filesize': 9700000},
    {'format_id': '251', 'ext': 'webm', 'vcodec': 'none', 'acodec': 'opus', 'abr': 140, 'filesize': 10000000},
    {
      'format_id': '137',
      'ext': 'mp4',
      'height': 1080,
      'vcodec': 'avc1.640028',
      'acodec': 'none',
      'filesize': 150000000,
    },
    {'format_id': '248', 'ext': 'webm', 'height': 1080, 'vcodec': 'vp9', 'acodec': 'none', 'filesize': 120000000},
    {'format_id': '136', 'ext': 'mp4', 'height': 720, 'vcodec': 'avc1.4d401f', 'acodec': 'none', 'filesize': 80000000},
    {'format_id': '135', 'ext': 'mp4', 'height': 480, 'vcodec': 'avc1.4d401e', 'acodec': 'none', 'filesize': 40000000},
    {'format_id': '18', 'ext': 'mp4', 'height': 360, 'vcodec': 'avc1.42001E', 'acodec': 'mp4a.40.2', 'tbr': 600},
  ],
};

Map<String, Object?> listJson(int n, {double each = 300}) => {
  '_type': 'playlist',
  'id': 'PL123',
  'title': 'Faith series',
  'uploader': 'Grace Church',
  'playlist_count': n,
  'entries': [
    for (var i = 0; i < n; i++) {'id': 'v$i', 'title': i == 2 ? '[Private video]' : 'Part ${i + 1}', 'duration': each},
  ],
};

void main() {
  group('links: found in shared text, cleaned, site and kind', () {
    test('a shared YouTube message: title + short link with tracking', () {
      final all = findLinks('Watch this sermon! https://youtu.be/abc123def45?si=XyZ123tracking 🔥');
      expect(all, hasLength(1));
      expect(all.single.url, 'https://youtu.be/abc123def45');
      expect(all.single.site.id, SiteId.youtube);
      expect(all.single.kind, LinkKind.single);
    });

    test('YouTube: video in a list, playlist, channel, shorts, live, mix, music, mobile', () {
      expect(link('https://www.youtube.com/watch?v=abc&list=PL1').kind, LinkKind.videoInList);
      expect(link('https://www.youtube.com/playlist?list=PL1').kind, LinkKind.playlist);
      expect(link('https://www.youtube.com/@GraceChurch').kind, LinkKind.channel);
      expect(link('https://www.youtube.com/@GraceChurch/videos').kind, LinkKind.channel);
      expect(link('https://youtube.com/shorts/xyz?feature=share').url, 'https://youtube.com/shorts/xyz');
      expect(link('https://www.youtube.com/live/xyz').kind, LinkKind.single);
      final mix = link('https://www.youtube.com/watch?v=abc&list=RDabc&start_radio=1');
      expect(mix.endlessMix, isTrue);
      expect(link('https://music.youtube.com/watch?v=abc').url, 'https://www.youtube.com/watch?v=abc');
      expect(link('https://m.youtube.com/watch?v=abc&pp=ygU').url, 'https://www.youtube.com/watch?v=abc');
      // the start time is kept
      expect(link('https://youtu.be/abc?t=95&si=x').url, 'https://youtu.be/abc?t=95');
    });

    test('Facebook, Instagram, TikTok, X: mobile pages and share tracking', () {
      expect(link('https://m.facebook.com/watch/?v=123&mibextid=abc').url, 'https://www.facebook.com/watch/?v=123');
      expect(link('https://www.facebook.com/share/v/1Eji9GMumn/').site.id, SiteId.facebook);
      expect(link('https://fb.watch/abcDEF/').site.id, SiteId.facebook);
      expect(link('https://www.instagram.com/reel/C1abc/?igsh=MTc4').url, 'https://www.instagram.com/reel/C1abc/');
      expect(link('https://vm.tiktok.com/ZMabc/').site.id, SiteId.tiktok);
      expect(
        link('https://www.tiktok.com/@user/video/123?is_from_webapp=1&sender_device=pc').url,
        'https://www.tiktok.com/@user/video/123',
      );
      expect(link('https://twitter.com/user/status/123?s=20&t=abc').url, 'https://twitter.com/user/status/123');
      expect(link('https://mobile.twitter.com/user/status/123').url, 'https://x.com/user/status/123');
    });

    test('links without https, at the end of a sentence, in brackets, twice', () {
      final all = findLinks('see youtu.be/abc123. Also (https://vimeo.com/22439234), and youtu.be/abc123 again');
      expect(all.map((l) => l.url), ['https://vimeo.com/22439234', 'https://youtu.be/abc123']);
    });

    test('other sites are tried as "Other site"; not-links are ignored', () {
      expect(link('https://www.dailymotion.com/video/x8abc').site.id, SiteId.dailymotion);
      expect(link('https://soundcloud.com/artist/song').site.soundSite, isTrue);
      expect(link('https://example.org/video.mp4').site.id, SiteId.other);
      expect(findLinks('no link here, just words'), isEmpty);
      expect(readLink('ftp://x.com/a'), isNull);
      expect(readLink('notaurl'), isNull);
    });

    test('work keys: same text → same key; different → different; safe characters', () {
      expect(workKeyOf('a'), workKeyOf('a'));
      expect(workKeyOf('a'), isNot(workKeyOf('b')));
      expect(RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(workKeyOf('https://youtu.be/x|720p video')), isTrue);
    });
  });

  group('choices: items and times', () {
    test('items: allowed forms and plain-word problems', () {
      for (final ok in ['', '1-5', '1,3,7', '10-', '-3', ' 2 - 4 , 9 ']) {
        expect(itemsProblem(ok), isNull, reason: ok);
      }
      expect(itemsProblem('abc'), isNotNull);
      expect(itemsProblem('5-2'), isNotNull);
      expect(itemsProblem(',,'), isNotNull);
      expect(itemsForYtDlp('1-5,8,10-'), '1:5,8,10:');
      expect(itemsForYtDlp('-3'), '-3:');
    });

    test('times: 1:05:09, 65:09, 90, 1.05.09; wrong ones are null', () {
      expect(parseClock('1:05:09'), const Duration(hours: 1, minutes: 5, seconds: 9));
      expect(parseClock('65:09'), const Duration(minutes: 65, seconds: 9));
      expect(parseClock('90'), const Duration(seconds: 90));
      expect(parseClock('1.05.09'), const Duration(hours: 1, minutes: 5, seconds: 9));
      expect(parseClock('1:75'), isNull);
      expect(parseClock('abc'), isNull);
      expect(parseClock(''), isNull);
      expect(clockOf(const Duration(hours: 1, minutes: 5, seconds: 9)), '1:05:09');
      expect(clockOf(const Duration(minutes: 4, seconds: 5)), '4:05');
    });
  });

  group('commands: sturdier than the PC commands', () {
    test('a video at 720p: sorting (not a hard filter), phone-friendly MP4, retries, continue, safe names', () {
      final args = downloadArgs(link('https://youtu.be/abc'), const DownloadChoice(quality: VideoQuality.p720));
      expect(valueOf(args, '-f'), 'bv*+ba/b');
      expect(valueOf(args, '-S'), 'res:720,vcodec:h264,acodec:aac');
      expect(valueOf(args, '--merge-output-format'), 'mp4');
      expect(args, containsAll(['--continue', '--no-playlist', '--windows-filenames', '--embed-metadata']));
      expect(valueOf(args, '--retries'), '10');
      expect(valueOf(args, '--fragment-retries'), '15');
      expect(valueOf(args, '-o'), '%(title).60B [%(id)s].%(ext)s');
      expect(args.last, 'https://youtu.be/abc', reason: 'the link is last');
      expect(args, isNot(contains('--extractor-args')), reason: 'the normal way first');
    });

    test('best / smallest / not phone-friendly', () {
      final best = downloadArgs(link('https://youtu.be/a'), const DownloadChoice(quality: VideoQuality.best));
      expect(valueOf(best, '-S'), 'res,vcodec:h264,acodec:aac');
      final small = downloadArgs(link('https://youtu.be/a'), const DownloadChoice(quality: VideoQuality.smallest));
      expect(valueOf(small, '-S'), '+res,vcodec:h264,acodec:aac,+size');
      final any = downloadArgs(
        link('https://youtu.be/a'),
        const DownloadChoice(quality: VideoQuality.p1080, phoneFriendly: false),
      );
      expect(valueOf(any, '-S'), 'res:1080');
      expect(valueOf(any, '--merge-output-format'), 'mp4/mkv');
      expect(any, isNot(contains('--remux-video')));
    });

    test('sound only: M4A without re-encoding when possible, MP3 192k / 64k, original, cover', () {
      final m4a = downloadArgs(link('https://youtu.be/a'), const DownloadChoice(kind: SaveKind.audio));
      expect(valueOf(m4a, '-f'), 'ba[acodec^=mp4a]/ba/b');
      expect(m4a, containsAll(['-x', '--embed-thumbnail']));
      expect(valueOf(m4a, '--audio-format'), 'm4a');
      final mp3 = downloadArgs(
        link('https://youtu.be/a'),
        const DownloadChoice(kind: SaveKind.audio, audioFormat: AudioFormat.mp3, audioSize: AudioSize.small),
      );
      expect(valueOf(mp3, '--audio-format'), 'mp3');
      expect(valueOf(mp3, '--audio-quality'), '64K');
      expect(valueOf(mp3, '-S'), 'abr~64');
      final original = downloadArgs(
        link('https://youtu.be/a'),
        const DownloadChoice(kind: SaveKind.audio, audioFormat: AudioFormat.original),
      );
      expect(original, isNot(contains('--audio-format')));
      expect(original, isNot(contains('--embed-thumbnail')), reason: 'some original formats can\'t take a cover');
    });

    test('lists: whole list skips broken items, items, live; a Mix stops at 50; "this video only"', () {
      final whole = downloadArgs(
        link('https://www.youtube.com/playlist?list=PL1'),
        const DownloadChoice(wholeList: true, items: '1-5,8'),
      );
      expect(whole, containsAll(['--yes-playlist', '--ignore-errors']));
      expect(valueOf(whole, '-I'), '1:5,8');
      expect(valueOf(whole, '--match-filter'), contains('!is_live'));
      expect(valueOf(whole, '-o'), startsWith('%(playlist_index)03d '));
      final mix = downloadArgs(
        link('https://www.youtube.com/watch?v=a&list=RDa'),
        const DownloadChoice(wholeList: true),
      );
      expect(valueOf(mix, '-I'), ':50');
      final one = downloadArgs(link('https://www.youtube.com/watch?v=a&list=PL1'), const DownloadChoice());
      expect(one, contains('--no-playlist'));
      expect(one, isNot(contains('--yes-playlist')));
      final badItems = downloadArgs(
        link('https://www.youtube.com/playlist?list=PL1'),
        const DownloadChoice(wholeList: true, items: 'abc'),
      );
      expect(badItems, isNot(contains('-I')));
    });

    test('a part of the video, a speed limit, subtitles', () {
      final args = downloadArgs(
        link('https://youtu.be/a'),
        const DownloadChoice(
          from: Duration(minutes: 30),
          to: Duration(hours: 1, minutes: 5, seconds: 9),
          speedLimitKb: 300,
          subtitles: Subtitles.auto,
          subtitleLangs: 'en.*,fr.*',
        ),
      );
      expect(valueOf(args, '--download-sections'), '*0:30:00-1:05:09');
      expect(valueOf(args, '-r'), '300K');
      expect(valueOf(args, '--sub-langs'), 'en.*,fr.*');
      expect(args, containsAll(['--write-subs', '--write-auto-subs', '--embed-subs']));
      final fromOnly = downloadArgs(link('https://youtu.be/a'), const DownloadChoice(from: Duration(seconds: 90)));
      expect(valueOf(fromOnly, '--download-sections'), '*0:01:30-inf');
    });

    test('tries change the command: client, single file, no subtitles / cover, IPv4, polite', () {
      final l = link('https://youtu.be/a');
      const c = DownloadChoice(subtitles: Subtitles.auto);
      final client = downloadArgs(l, c, attempt: const Attempt(youtubeClients: 'android_vr,ios'));
      expect(valueOf(client, '--extractor-args'), 'youtube:player_client=android_vr,ios');
      expect(
        valueOf(downloadArgs(l, c, attempt: const Attempt(simpleFormat: true)), '-f'),
        startsWith('b[acodec!=none]'),
      );
      final single = downloadArgs(l, c, attempt: const Attempt(singleFile: true));
      expect(valueOf(single, '-f'), 'b/bv*+ba');
      expect(single, isNot(contains('--remux-video')));
      expect(downloadArgs(l, c, attempt: const Attempt(noSubtitles: true)), isNot(contains('--write-subs')));
      expect(
        downloadArgs(l, const DownloadChoice(kind: SaveKind.audio), attempt: const Attempt(noCover: true)),
        isNot(contains('--embed-thumbnail')),
      );
      expect(downloadArgs(l, c, attempt: const Attempt(ipv4: true)), contains('-4'));
      expect(downloadArgs(l, c, attempt: const Attempt(polite: true)), contains('--sleep-requests'));
      // Other sites never get YouTube's client option.
      final fb = downloadArgs(link('https://fb.watch/x/'), c, attempt: const Attempt(youtubeClients: 'android'));
      expect(fb, isNot(contains('--extractor-args')));
    });

    test('reading a link: -J, flat lists, this video only / whole list, big lists limited', () {
      final single = infoArgs(link('https://youtu.be/a'), wholeList: false);
      expect(single.first, '-J');
      expect(single, contains('--flat-playlist'));
      expect(single, isNot(contains('--no-playlist')));
      final inList = infoArgs(link('https://www.youtube.com/watch?v=a&list=PL1'), wholeList: false);
      expect(inList, contains('--no-playlist'));
      final whole = infoArgs(link('https://www.youtube.com/@church'), wholeList: true);
      expect(valueOf(whole, '-I'), ':1000');
    });
  });

  group('Advanced: extra options are checked', () {
    test('harmless options pass, with values and quotes', () {
      final r = checkExtraOptions('--embed-chapters --sponsorblock-remove "sponsor,intro" --sleep-interval 2');
      expect(r.ok, isTrue);
      expect(r.args, ['--embed-chapters', '--sponsorblock-remove', 'sponsor,intro', '--sleep-interval', '2']);
    });

    test('dangerous / app-breaking options are refused (also in groups and with =)', () {
      for (final bad in [
        '--exec "rm -rf /"',
        '-o /sdcard/x.mp4',
        '--output=/x',
        '--cookies-from-browser chrome',
        '--cookies c.txt',
        '-a list.txt',
        '--config-location x',
        '-xo x',
        '--print title',
        '-q',
        '--netrc',
        '--proxy http://1.2.3.4',
        '-U',
      ]) {
        final r = checkExtraOptions(bad);
        expect(r.refused, isNotEmpty, reason: bad);
        expect(r.ok, isFalse, reason: bad);
      }
    });

    test('"yt-dlp" and the link typed by habit are left out; stray words and open quotes explained', () {
      final r = checkExtraOptions('yt-dlp --embed-chapters https://youtu.be/a');
      expect(r.ok, isTrue);
      expect(r.args, ['--embed-chapters']);
      expect(checkExtraOptions('hello').problem, isNotNull);
      expect(checkExtraOptions('--sub-langs "en').problem, isNotNull);
      expect(checkExtraOptions('').ok, isTrue);
    });

    test('the command preview quotes what needs quotes', () {
      expect(commandPreview(['-f', 'bv*+ba/b', 'https://youtu.be/a']), 'yt-dlp -f "bv*+ba/b" https://youtu.be/a');
      expect(commandPreview(['-o', '%(title).60B [%(id)s].%(ext)s']), 'yt-dlp -o "%(title).60B [%(id)s].%(ext)s"');
    });
  });

  group('failures: real yt-dlp messages', () {
    final cases = <String, FailureKind>{
      "ERROR: [youtube] abc: Sign in to confirm you’re not a bot. Use --cookies-from-browser or --cookies for the authentication.":
          FailureKind.botCheck,
      "ERROR: [youtube] abc: Private video. Sign in if you've been granted access to this video. Use --cookies":
          FailureKind.private,
      'ERROR: [youtube] abc: Sign in to confirm your age. This video may be inappropriate for some users. Use --cookies':
          FailureKind.ageLimit,
      'ERROR: [youtube] abc: Video unavailable. This video is no longer available because the YouTube account associated with this video has been terminated.':
          FailureKind.removed,
      'ERROR: [youtube] abc: Video unavailable. The uploader has not made this video available in your country':
          FailureKind.geoBlocked,
      'ERROR: [youtube] abc: This live event will begin in 3 hours.': FailureKind.upcoming,
      'ERROR: [youtube] abc: Premieres in 2 hours': FailureKind.upcoming,
      'ERROR: [youtube] abc: Join this channel to get access to members-only content like this video':
          FailureKind.membersOnly,
      'ERROR: [youtube] abc: Requested format is not available. Use --list-formats for a list of available formats':
          FailureKind.formatMissing,
      'ERROR: unable to download video data: HTTP Error 403: Forbidden': FailureKind.forbidden,
      'ERROR: [Instagram] C1: Requested content is not available, rate-limit reached or login required. Use --cookies, --cookies-from-browser':
          FailureKind.loginNeeded,
      'ERROR: [facebook] 123: Cannot parse data; please report this issue on https://github.com/yt-dlp/yt-dlp/issues . Confirm you are on the latest version using yt-dlp -U':
          FailureKind.outdated,
      'ERROR: [generic] Unsupported URL: https://example.com/': FailureKind.unsupported,
      'ERROR: Unable to download webpage: <urlopen error [Errno 7] No address associated with hostname>':
          FailureKind.network,
      'ERROR: Postprocessing: Conversion failed!': FailureKind.mergeFailed,
      "ERROR: Unable to download video subtitles for 'en': HTTP Error 429: Too Many Requests": FailureKind.subtitles,
      'ERROR: [youtube] abc: HTTP Error 429: Too Many Requests': FailureKind.tooManyRequests,
      'ERROR: [youtube] abc: This video is DRM protected': FailureKind.drm,
      'ERROR: [youtube:tab] PL1: The playlist does not exist.': FailureKind.removed,
      'ERROR: [youtube] abc: This video requires payment to watch.': FailureKind.paid,
      'ERROR: [twitter] 123: No video could be found in this tweet': FailureKind.unsupported,
      'ERROR: [TikTok] 123: Your IP address is blocked from accessing this post': FailureKind.forbidden,
      'ERROR: [youtube] abc: The following content is not available on this app.': FailureKind.forbidden,
      'ERROR: something nobody has seen before': FailureKind.unknown,
    };
    for (final e in cases.entries) {
      test(e.value.name, () => expect(classifyFailure('failed', e.key), e.value, reason: e.key));
    }

    test('warnings are not the problem: only ERROR lines count', () {
      const text =
          'WARNING: [youtube] Unable to download subtitles\nWARNING: nsig extraction failed\n'
          'ERROR: [youtube] abc: Private video.';
      expect(classifyFailure('failed', text), FailureKind.private);
    });

    test('channel codes: cancelled, storage full, nothing, not ready', () {
      expect(classifyFailure('cancelled', null), FailureKind.cancelled);
      expect(classifyFailure('storage_full', 'x'), FailureKind.storageFull);
      expect(classifyFailure('failed', 'OSError: [Errno 28] No space left on device'), FailureKind.storageFull);
      expect(classifyFailure('nothing', null), FailureKind.nothing);
      expect(classifyFailure('not_ready', null), FailureKind.notReady);
    });
  });

  group('tries: what the app does by itself', () {
    test('YouTube bot check: other clients one by one, then update, then stop', () {
      var a = const Attempt();
      final clients = <String?>[];
      while (true) {
        final next = nextAttempt(a, FailureKind.botCheck, youtube: true);
        if (next == null) break;
        clients.add(next.youtubeClients);
        a = next;
      }
      expect(clients.take(youtubeClientLadder.length), youtubeClientLadder);
      expect(a.updated, isTrue);
      expect(a.round, lessThan(maxRounds));
    });

    test('format missing: simple format → single file → client → update', () {
      final a1 = nextAttempt(const Attempt(), FailureKind.formatMissing, youtube: true)!;
      expect(a1.simpleFormat, isTrue);
      final a2 = nextAttempt(a1, FailureKind.formatMissing, youtube: true)!;
      expect(a2.singleFile, isTrue);
      final a3 = nextAttempt(a2, FailureKind.formatMissing, youtube: true)!;
      expect(a3.youtubeClients, youtubeClientLadder.first);
    });

    test('outdated: update first, once', () {
      final a1 = nextAttempt(const Attempt(), FailureKind.outdated, youtube: false)!;
      expect(a1.updateFirst, isTrue);
      final a2 = nextAttempt(a1, FailureKind.outdated, youtube: false)!;
      expect(a2.updateFirst, isFalse);
      expect(a2.simpleFormat, isTrue);
      expect(nextAttempt(a2, FailureKind.outdated, youtube: false), isNull);
    });

    test('network: waits longer each time, then IPv4, then stops', () {
      var a = const Attempt();
      final waits = <int>[];
      while (true) {
        final next = nextAttempt(a, FailureKind.network, youtube: false);
        if (next == null) break;
        waits.add(next.wait.inSeconds);
        a = next;
      }
      expect(waits.take(3), [5, 10, 15]);
      expect(a.ipv4, isTrue);
    });

    test('too many requests: wait and go slower once; subtitles / cover: drop them once', () {
      final polite = nextAttempt(const Attempt(), FailureKind.tooManyRequests, youtube: false)!;
      expect(polite.polite, isTrue);
      expect(polite.wait, greaterThan(Duration.zero));
      expect(nextAttempt(polite, FailureKind.tooManyRequests, youtube: false), isNull);
      expect(nextAttempt(const Attempt(), FailureKind.subtitles, youtube: true)!.noSubtitles, isTrue);
      expect(nextAttempt(const Attempt(noSubtitles: true), FailureKind.subtitles, youtube: true), isNull);
      expect(nextAttempt(const Attempt(), FailureKind.thumbnail, youtube: true)!.noCover, isTrue);
    });

    test('final problems stop at once; never more than maxRounds', () {
      for (final k in FailureKind.values.where((k) => k.isFinal)) {
        expect(nextAttempt(const Attempt(), k, youtube: true), isNull, reason: k.name);
      }
      expect(nextAttempt(const Attempt(round: maxRounds - 1), FailureKind.network, youtube: true), isNull);
    });
  });

  group('what yt-dlp says: reading and sizes', () {
    test('a video: title, length, picture, sizes, qualities that exist', () {
      final info = MediaInfo.fromJson(videoJson());
      expect(info.title, 'Sunday service — faith that works');
      expect(info.isList, isFalse);
      expect(info.heights, [1080, 720, 480, 360]);
      expect(info.offeredQualities, [
        VideoQuality.best,
        VideoQuality.p1080,
        VideoQuality.p720,
        VideoQuality.p480,
        VideoQuality.p360,
      ]);
      // 720p H.264 (80 MB) + AAC (9.7 MB)
      expect(estimateBytes(info, const DownloadChoice(quality: VideoQuality.p720)), 89700000);
      // phone-friendly picks H.264 at 1080p (150 MB), not VP9
      expect(estimateBytes(info, const DownloadChoice(quality: VideoQuality.p1080)), 159700000);
      expect(estimateBytes(info, const DownloadChoice(kind: SaveKind.audio)), 9700000);
      // half of the video → about half the size
      final half = estimateBytes(info, const DownloadChoice(quality: VideoQuality.p720, to: Duration(minutes: 5)))!;
      expect(half, closeTo(89700000 / 2, 1000));
    });

    test('a list (flat): items, private ones, total length; sizes are typical guesses', () {
      final info = MediaInfo.fromJson(listJson(5));
      expect(info.isList, isTrue);
      expect(info.listCount, 5);
      expect(info.unavailableCount, 1);
      expect(info.listSeconds, 1200);
      final bytes = estimateBytes(info, const DownloadChoice(quality: VideoQuality.p480, wholeList: true))!;
      expect(bytes, greaterThan(100 * 1024 * 1024));
      expect(bytes, lessThan(400 * 1024 * 1024));
    });

    test('yt-dlp output with warnings before the JSON; broken output is null', () {
      final out = 'WARNING: something\n${jsonEncode(videoJson())}\n';
      expect(MediaInfo.tryParse(out)?.id, 'abc123def45');
      expect(MediaInfo.tryParse('not json at all'), isNull);
      expect(MediaInfo.tryParse(''), isNull);
    });

    test('odd sites: no formats, unknown codecs, live / upcoming, missing title', () {
      final tiktok = MediaInfo.fromJson({
        'id': '7',
        'duration': 30,
        'formats': [
          {'format_id': 'h264_540p', 'ext': 'mp4', 'height': 1024, 'width': 576},
        ],
      });
      expect(tiktok.title, '7');
      expect(tiktok.heights, [1024]);
      expect(tiktok.formats.single.hasAudio, isTrue, reason: 'unknown codec = assume picture + sound');
      expect(estimateBytes(tiktok, const DownloadChoice()), isNotNull);
      expect(MediaInfo.fromJson(videoJson(live: 'is_live')).live, LiveState.live);
      expect(MediaInfo.fromJson(videoJson(live: 'is_upcoming')).live, LiveState.upcoming);
      expect(MediaInfo.fromJson(const {'title': 'x'}).offeredQualities, contains(VideoQuality.p720));
    });

    test('size labels', () {
      expect(sizeLabel(500), '1 KB');
      expect(sizeLabel(89700000), '86 MB');
      expect(sizeLabel(1610612736), '1.5 GB');
    });
  });

  group('recommendations', () {
    final youtube = siteOf(SiteId.youtube);
    const gb = 1024 * 1024 * 1024;

    test('a long sermon → sound only, and why', () {
      final info = MediaInfo.fromJson(videoJson(duration: 2 * 3600));
      final a = recommend(info, youtube, network: Network.mobile, freeBytes: 20 * gb);
      expect(a.choice.kind, SaveKind.audio);
      expect(a.reasons, contains(AdviceReason.longTalkSound));
    });

    test('a 10-minute video: 480p on mobile data, 1080p on Wi-Fi', () {
      final info = MediaInfo.fromJson(videoJson());
      expect(recommend(info, youtube, network: Network.mobile, freeBytes: 20 * gb).choice.quality, VideoQuality.p480);
      expect(recommend(info, youtube, network: Network.wifi, freeBytes: 20 * gb).choice.quality, VideoQuality.p1080);
    });

    test('short clips and short-video sites: sharp picture', () {
      final clip = MediaInfo.fromJson(videoJson(duration: 45));
      final a = recommend(clip, siteOf(SiteId.tiktok), network: Network.mobile, freeBytes: 20 * gb);
      expect(a.choice.kind, SaveKind.video);
      expect(a.choice.quality, VideoQuality.p720);
      expect(a.reasons, contains(AdviceReason.shortClip));
    });

    test('not enough space: a smaller size is chosen, and a warning when even that does not fit', () {
      final info = MediaInfo.fromJson(videoJson());
      final roomy = recommend(info, youtube, network: Network.wifi, freeBytes: 20 * gb);
      expect(roomy.choice.quality, VideoQuality.p1080);
      final tight = recommend(info, youtube, network: Network.wifi, freeBytes: 200 * 1024 * 1024 + 60000000);
      expect(tight.choice.quality.height, lessThan(1080));
      final full = recommend(info, youtube, network: Network.wifi, freeBytes: 10 * 1024 * 1024);
      expect(full.reasons, contains(AdviceReason.noSpace));
    });

    test('lists: big list → smaller, private items mentioned; music sites → sound; live / login / offline', () {
      final big = recommend(MediaInfo.fromJson(listJson(30)), youtube, network: Network.wifi, freeBytes: 50 * gb);
      expect(big.reasons, containsAll([AdviceReason.bigList, AdviceReason.skippedItems]));
      expect(big.choice.quality.height, lessThanOrEqualTo(480));
      expect(big.choice.wholeList, isTrue);
      final sc = recommend(
        MediaInfo.fromJson(videoJson()),
        siteOf(SiteId.soundcloud),
        network: Network.wifi,
        freeBytes: gb * 9,
      );
      expect(sc.choice.kind, SaveKind.audio);
      final live = recommend(
        MediaInfo.fromJson(videoJson(live: 'is_live')),
        youtube,
        network: Network.wifi,
        freeBytes: gb * 9,
      );
      expect(live.blocked, isTrue);
      final ig = recommend(
        MediaInfo.fromJson(videoJson(duration: 30)),
        siteOf(SiteId.instagram),
        network: Network.none,
        freeBytes: gb * 9,
      );
      expect(ig.reasons, containsAll([AdviceReason.loginOften, AdviceReason.offline]));
    });

    test('never more than the video has', () {
      final small = MediaInfo.fromJson({
        'title': 'old clip',
        'duration': 120,
        'formats': [
          {'format_id': '18', 'ext': 'mp4', 'height': 360, 'vcodec': 'avc1', 'acodec': 'mp4a', 'tbr': 500},
        ],
      });
      final a = recommend(small, youtube, network: Network.wifi, freeBytes: gb * 9);
      expect(a.choice.quality, VideoQuality.p360);
    });
  });

  test('no tools (16 KB phone): a video is one ready-made file, nothing joined or embedded', () {
    final args = downloadArgs(
      readLink('https://youtu.be/abc')!,
      const DownloadChoice(quality: VideoQuality.p720),
      attempt: const Attempt(noTools: true).next(singleFile: true),
    );
    final f = args.indexOf('-f');
    expect(args[f + 1], 'b[acodec!=none][vcodec!=none]/b');
    for (final o in ['--merge-output-format', '--remux-video', '--embed-subs', '--embed-metadata']) {
      expect(args, isNot(contains(o)), reason: o);
    }
    expect(args, containsAllInOrder(['--downloader', 'm3u8:native']));
  });

  test(
    'Vimeo "web client only works when logged-in": embed address, then its android client, then the login message',
    () {
      const msg = 'ERROR: [vimeo] 76979871: The web client only works when logged-in. Use --cookies, …';
      final kind = classifyFailure('failed', msg);
      expect(kind, FailureKind.clientNeedsLogin);
      expect(kind.isFinal, isFalse);
      final link = readLink('https://vimeo.com/76979871')!;
      var a = nextAttempt(const Attempt(), kind, youtube: false, vimeo: true)!;
      expect(a.vimeoEmbed, isTrue);
      expect(infoArgs(link, wholeList: false, attempt: a).last, 'https://player.vimeo.com/video/76979871');
      expect(
        downloadArgs(readLink('https://vimeo.com/123/ab12cd')!, const DownloadChoice(), attempt: a).last,
        'https://player.vimeo.com/video/123?h=ab12cd',
        reason: 'unlisted videos keep their key',
      );
      const android =
          'ERROR: [vimeo] 1: The android client is unable to fetch new OAuth tokens and is only intended '
          'for use with previously cached tokens';
      expect(classifyFailure('failed', android), FailureKind.clientNeedsLogin);
      a = nextAttempt(a, kind, youtube: false, vimeo: true)!;
      expect(a.vimeoClient, 'android');
      expect(
        infoArgs(link, wholeList: false, attempt: a),
        containsAllInOrder(['--extractor-args', 'vimeo:client=android']),
      );
      a = nextAttempt(a, kind, youtube: false, vimeo: true)!;
      expect(a.updateFirst, isTrue, reason: 'last: a newer yt-dlp');
      expect(nextAttempt(a, kind, youtube: false, vimeo: true), isNull);
      // Other sites: the link as it is, no Vimeo option.
      final yt = infoArgs(readLink('https://youtu.be/abc')!, wholeList: false, attempt: a);
      expect(yt.last, 'https://youtu.be/abc');
      expect(yt, isNot(contains('vimeo:client=android')));
    },
  );
}
