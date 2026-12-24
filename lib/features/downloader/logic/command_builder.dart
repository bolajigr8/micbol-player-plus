/// MICBOL Player Plus (D-40): the yt-dlp options for reading a link and for downloading it. Pure Dart (unit-tested).
///
/// Michael's PC commands (`-f "bestvideo[height<=1080]+bestaudio/best"`, `player_client=android`,
/// `--restrict-filenames -o "%(title).30B [%(id)s].%(ext)s"`) are the starting point, made sturdier:
/// * quality by sorting (`-S res:720`) instead of a hard filter: a video that has no 720p still downloads (nearest);
/// * phone-friendly MP4: H.264 picture + AAC sound preferred, joined into .mp4 (plays and shares everywhere);
/// * retries for pages, pieces and the extractor, and `--continue` so a broken download goes on where it stopped;
/// * lists: broken / private items are skipped, items already downloaded are not downloaded again (archive), a
///   YouTube "Mix" (never ends) is cut at 50, live / upcoming items are skipped;
/// * short, safe file names that every phone and computer accepts;
/// * when something fails, failure.dart picks the next try (another YouTube client, a single-file format, …).
///
/// The app adds only the folder (-P), the cache and progress options on the phone (Downloader.kt).
library;

import 'download_choice.dart';
import 'failure.dart';
import 'sites.dart';

/// Options to read what is behind a link (title, length, sizes, list items) without downloading.
List<String> infoArgs(FoundLink link, {required bool wholeList, Attempt attempt = const Attempt()}) => [
  '-J',
  '--flat-playlist',
  if (link.hasList && !wholeList) '--no-playlist' else if (link.hasList) '--yes-playlist',
  // Big channels / endless mixes: read the first ones only.
  if (link.hasList && wholeList) ...['-I', link.endlessMix ? ':50' : ':1000'],
  ..._network(attempt),
  ..._siteFixes(link, attempt),
  _urlFor(link, attempt),
];

/// The address given to yt-dlp: the link itself, or Vimeo's embed address on a retry
/// (vimeo.com/123 → player.vimeo.com/video/123; an unlisted vimeo.com/123/abc → …/video/123?h=abc).
String _urlFor(FoundLink link, Attempt attempt) {
  if (!attempt.vimeoEmbed || link.site.id != SiteId.vimeo) return link.url;
  final m = RegExp(r'^https?://(?:www\.)?vimeo\.com/(?:channels/[^/]+/|groups/[^/]+/videos/)?(\d+)(?:/([0-9a-f]+))?')
      .firstMatch(link.url);
  if (m == null) return link.url;
  final hash = m.group(2);
  return 'https://player.vimeo.com/video/${m.group(1)}${hash == null ? '' : '?h=$hash'}';
}

List<String> _network(Attempt attempt) => [
  '--socket-timeout',
  '30',
  '--retries',
  '10',
  '--extractor-retries',
  '3',
  '--retry-sleep',
  'http:exp=1:20',
  '--retry-sleep',
  'extractor:exp=1:10',
  if (attempt.ipv4) '-4',
  if (attempt.polite) ...['--sleep-requests', '1.5', '--sleep-interval', '3', '--max-sleep-interval', '8'],
];

List<String> _siteFixes(FoundLink link, Attempt attempt) => [
  if (link.site.id == SiteId.youtube && attempt.youtubeClients != null) ...[
    '--extractor-args',
    'youtube:player_client=${attempt.youtubeClients}',
  ],
  if (link.site.id == SiteId.vimeo && attempt.vimeoClient != null) ...[
    '--extractor-args',
    'vimeo:client=${attempt.vimeoClient}',
  ],
];

/// Options to download [link] as [choice]. [listTitle]: the list's name when the whole list is downloaded.
List<String> downloadArgs(
  FoundLink link,
  DownloadChoice choice, {
  Attempt attempt = const Attempt(),
  List<String> extra = const [],
}) {
  final list = link.hasList && choice.wholeList;
  final args = <String>[
    ..._network(attempt),
    '--fragment-retries',
    '15',
    '--file-access-retries',
    '5',
    '--retry-sleep',
    'fragment:exp=1:20',
    '--continue',
    '--no-mtime',
    '--concurrent-fragments',
    '4',
    // Names: safe on every phone / computer, never too long (Michael's -o idea, a bit longer and with the id so two
    // videos with the same title never overwrite each other).
    '--windows-filenames',
    '--trim-filenames',
    '160',
    '-o',
    _nameTemplate(choice, list),
    // Without ffmpeg: no title/cover written into the file, no repairs, and the built-in downloader for streams.
    if (attempt.noTools) ...['--fixup', 'never', '--downloader', 'm3u8:native'] else '--embed-metadata',
    ..._siteFixes(link, attempt),
  ];

  // ---- what to download ------------------------------------------------------------------------------------------
  if (choice.kind == SaveKind.audio) {
    args.addAll(_audio(choice, attempt));
  } else {
    args.addAll(_video(choice, attempt));
  }

  // ---- lists ----------------------------------------------------------------------------------------------------
  if (link.hasList) {
    if (list) {
      args.addAll(['--yes-playlist', '--ignore-errors', '--match-filter', '!is_live & live_status!=is_upcoming']);
      final items = choice.items.trim();
      if (items.isNotEmpty && itemsProblem(items) == null) {
        args.addAll(['-I', itemsForYtDlp(items)]);
      } else if (link.endlessMix) {
        args.addAll(['-I', ':50']);
      }
    } else {
      args.add('--no-playlist');
    }
  } else {
    args.add('--no-playlist');
  }

  // ---- part of the video -------------------------------------------------------------------------------------------
  if (choice.isPart && !list && !attempt.noTools) {
    final from = choice.from ?? Duration.zero;
    final to = choice.to;
    args.addAll(['--download-sections', '*${_hms(from)}-${to == null ? 'inf' : _hms(to)}']);
  }

  // ---- data -----------------------------------------------------------------------------------------------------
  if (choice.speedLimitKb > 0) args.addAll(['-r', '${choice.speedLimitKb}K']);

  args.addAll(extra);
  args.add(_urlFor(link, attempt));
  return args;
}

String _hms(Duration d) =>
    '${d.inHours}:${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

String _nameTemplate(DownloadChoice c, bool list) {
  final title = c.nameStyle == NameStyle.short ? '%(title).60B' : '%(title).150B';
  final index = list ? '%(playlist_index)03d ' : '';
  return '$index$title [%(id)s].%(ext)s';
}

List<String> _video(DownloadChoice c, Attempt attempt) {
  final h = c.quality.height;
  final res = switch (c.quality) {
    VideoQuality.best => 'res',
    VideoQuality.smallest => '+res',
    _ => 'res:$h',
  };
  final sort = [
    res,
    if (c.phoneFriendly) ...['vcodec:h264', 'acodec:aac'],
    if (c.quality == VideoQuality.smallest) '+size',
  ].join(',');
  if (attempt.noTools) {
    // One ready-made file with picture and sound: nothing to join.
    return ['-f', 'b[acodec!=none][vcodec!=none]/b', '-S', sort];
  }
  final format = attempt.singleFile
      ? 'b/bv*+ba'
      : attempt.simpleFormat
      // A ready-made file with sound first: nothing to join (fixes ffmpeg / joining failures).
      ? 'b[acodec!=none][vcodec!=none]/b/bv*+ba'
      // Picture + sound joined; else the best single file (like Michael's "…+bestaudio/best").
      : 'bv*+ba/b';
  return [
    '-f',
    format,
    '-S',
    sort,
    '--merge-output-format',
    c.phoneFriendly ? 'mp4' : 'mp4/mkv',
    if (c.phoneFriendly && !attempt.singleFile) ...['--remux-video', 'mp4'],
    if (c.subtitles == Subtitles.auto && !attempt.noSubtitles) ...[
      '--write-subs',
      '--write-auto-subs',
      '--sub-langs',
      c.subtitleLangs.trim().isEmpty ? 'en.*,en' : c.subtitleLangs.trim(),
      '--embed-subs',
      '--convert-subs',
      'srt',
    ],
  ];
}

List<String> _audio(DownloadChoice c, Attempt attempt) {
  final small = c.audioSize == AudioSize.small;
  final format = switch (c.audioFormat) {
    AudioFormat.m4a => 'ba[acodec^=mp4a]/ba/b',
    AudioFormat.original => 'ba/b',
    AudioFormat.mp3 => 'ba/b',
  };
  if (attempt.noTools) {
    // The sound as the site gives it (M4A first: plays everywhere); no converting to MP3.
    return [
      '-f',
      'ba[acodec^=mp4a]/ba/b',
      if (small) ...['-S', 'abr~64'],
    ];
  }
  final cover = c.coverPicture && !attempt.noCover && c.audioFormat != AudioFormat.original;
  return [
    '-f',
    attempt.singleFile ? 'b' : format,
    if (small) ...['-S', 'abr~64'],
    '-x',
    ...switch (c.audioFormat) {
      AudioFormat.m4a => ['--audio-format', 'm4a'],
      AudioFormat.mp3 => ['--audio-format', 'mp3', '--audio-quality', small ? '64K' : '192K'],
      AudioFormat.original => const <String>[],
    },
    if (cover) ...['--embed-thumbnail', '--convert-thumbnails', 'jpg'],
  ];
}

// ---- Advanced: extra options typed by the person ---------------------------------------------------------------------

/// Options that are never taken from the person: they could run programs, read secrets, write outside the app's
/// folder, log in, or break the app's own progress / saving.
const Set<String> refusedOptions = {
  '--exec',
  '--exec-before-download',
  '--no-exec',
  '-o',
  '--output',
  '-P',
  '--paths',
  '--cookies',
  '--cookies-from-browser',
  '--no-cookies-from-browser',
  '--config-location',
  '--config-locations',
  '-a',
  '--batch-file',
  '--load-info-json',
  '--ffmpeg-location',
  '--plugin-dirs',
  '--netrc',
  '--netrc-location',
  '--netrc-cmd',
  '-u',
  '--username',
  '-p',
  '--password',
  '--twofactor',
  '-2',
  '--video-password',
  '--ap-mso',
  '--ap-username',
  '--ap-password',
  '-U',
  '--update',
  '--update-to',
  '--print-to-file',
  '--download-archive',
  '--cache-dir',
  '--js-runtimes',
  '--remote-components',
  '--enable-file-urls',
  '--external-downloader',
  '--downloader',
  '--external-downloader-args',
  '--downloader-args',
  '--use-postprocessor',
  '--postprocessor-args',
  '--ppa',
  '--alias',
  '-j',
  '--dump-json',
  '-J',
  '--dump-single-json',
  '-s',
  '--simulate',
  '--skip-download',
  '--print',
  '-O',
  '-F',
  '--list-formats',
  '-q',
  '--quiet',
  '--no-progress',
  '--progress-template',
  '--newline',
  '--no-simulate',
  '--load-pages',
  '--write-pages',
  '--print-traffic',
  '--client-certificate',
  '--client-certificate-key',
  '--client-certificate-password',
  '--legacy-server-connect',
  '--no-check-certificates',
  '--proxy',
  '--geo-verification-proxy',
};

/// Short options that are refused anywhere in a group like "-xk".
const String _refusedShort = 'oPaupUjJsqFO2';

class ExtraOptions {
  const ExtraOptions(this.args, this.refused, {this.problem});

  final List<String> args;

  /// The refused options that were typed (shown to the person).
  final List<String> refused;

  /// Another problem in plain words (an open quote, a word that is not an option).
  final String? problem;

  bool get ok => refused.isEmpty && problem == null;
}

/// Splits [text] like a command line: spaces separate, "…" and '…' keep spaces.
List<String>? splitCommandLine(String text) {
  final out = <String>[];
  final buf = StringBuffer();
  String? quote;
  var any = false;
  for (final ch in text.split('')) {
    if (quote != null) {
      if (ch == quote) {
        quote = null;
      } else {
        buf.write(ch);
      }
      continue;
    }
    if (ch == '"' || ch == "'") {
      quote = ch;
      any = true;
    } else if (ch.trim().isEmpty) {
      if (buf.isNotEmpty || any) out.add(buf.toString());
      buf.clear();
      any = false;
    } else {
      buf.write(ch);
    }
  }
  if (quote != null) return null;
  if (buf.isNotEmpty || any) out.add(buf.toString());
  return out;
}

/// Checks the Advanced box. "yt-dlp" or a link typed in by habit is left out.
ExtraOptions checkExtraOptions(String text) {
  final words = splitCommandLine(text);
  if (words == null) return const ExtraOptions([], [], problem: 'A quote mark " is not closed');
  final args = <String>[];
  final refused = <String>[];
  String? problem;
  var lastWasOption = false;
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (i == 0 && (w == 'yt-dlp' || w == 'yt-dlp.exe')) continue;
    if (w.startsWith('-') && w.length > 1 && !RegExp(r'^-\d').hasMatch(w)) {
      final name = w.contains('=') ? w.substring(0, w.indexOf('=')) : w;
      final shortGroup = !name.startsWith('--') && name.length > 2;
      final bad =
          refusedOptions.contains(name) ||
          (shortGroup && name.substring(1).split('').any(_refusedShort.contains)) ||
          name.startsWith('--exec') ||
          name.startsWith('--cookies') ||
          name.startsWith('--netrc');
      if (bad) {
        refused.add(name);
        lastWasOption = false;
        // Skip the value of a refused option too.
        if (!w.contains('=') && i + 1 < words.length && !words[i + 1].startsWith('-')) i++;
        continue;
      }
      args.add(w);
      lastWasOption = true;
      continue;
    }
    final previous = args.isEmpty ? '' : args.last;
    // The link typed again: left out, unless it is the value of an option that takes an address.
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(w) &&
        !(lastWasOption && const {'--referer', '--sponsorblock-api', '--add-headers'}.contains(previous))) {
      lastWasOption = false;
      continue;
    }
    if (!lastWasOption) {
      problem ??= '"$w" is not an option. Options start with -';
      continue;
    }
    args.add(w);
    lastWasOption = false;
  }
  return ExtraOptions(args, refused, problem: problem);
}

/// The command as it would be typed on a computer (shown under Advanced, and to copy).
String commandPreview(List<String> args) {
  String quote(String a) =>
      a.isEmpty || RegExp(r'''[\s"'&|<>()*!$`;\\]''').hasMatch(a) ? '"${a.replaceAll('"', r'\"')}"' : a;
  return ['yt-dlp', ...args.map(quote)].join(' ');
}
