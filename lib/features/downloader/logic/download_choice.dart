/// MICBOL Player Plus (D-40): what the person chose to download. Pure Dart.
library;

enum SaveKind { video, audio }

/// Highest picture size. [height] null = no limit (best) / the smallest there is.
enum VideoQuality {
  best(null, 'Best'),
  p2160(2160, '4K'),
  p1440(1440, '1440p'),
  p1080(1080, '1080p'),
  p720(720, '720p'),
  p480(480, '480p'),
  p360(360, '360p'),
  p240(240, '240p'),
  smallest(null, 'Smallest');

  const VideoQuality(this.height, this.label);
  final int? height;
  final String label;
}

enum AudioFormat {
  /// M4A (AAC): plays everywhere, usually no re-encoding needed.
  m4a('M4A'),

  /// MP3: for old players and car radios (re-encoded on the phone: slower).
  mp3('MP3'),

  /// What the site has (often Opus): fastest, smallest.
  original('Original');

  const AudioFormat(this.label);
  final String label;
}

enum AudioSize {
  best('Best'),

  /// About 64 kb/s: talks and sermons sound fine, half the size.
  small('Smaller');

  const AudioSize(this.label);
  final String label;
}

enum Subtitles { off, auto }

enum NameStyle {
  /// "Title [id]" with the title cut at about 60 letters.
  short,

  /// The whole title.
  full,
}

class DownloadChoice {
  const DownloadChoice({
    this.kind = SaveKind.video,
    this.quality = VideoQuality.p720,
    this.audioFormat = AudioFormat.m4a,
    this.audioSize = AudioSize.best,
    this.wholeList = false,
    this.items = '',
    this.from,
    this.to,
    this.subtitles = Subtitles.off,
    this.subtitleLangs = 'en.*,en',
    this.speedLimitKb = 0,
    this.phoneFriendly = true,
    this.coverPicture = true,
    this.nameStyle = NameStyle.short,
    this.extra = '',
  });

  final SaveKind kind;
  final VideoQuality quality;
  final AudioFormat audioFormat;
  final AudioSize audioSize;

  /// The whole list / channel (true) or just the video in the link (false).
  final bool wholeList;

  /// Which items of a list, e.g. "1-5,8,10-" (empty = all). Checked by [itemsProblem].
  final String items;

  /// Only a part of the video (both may be null = the whole video).
  final Duration? from;
  final Duration? to;

  final Subtitles subtitles;

  /// yt-dlp language list, e.g. "en.*,en".
  final String subtitleLangs;

  /// Speed limit in KB/s (0 = no limit): leaves data for other apps / spreads a bundle.
  final int speedLimitKb;

  /// MP4 with H.264 video + AAC sound: plays on every phone, shares on WhatsApp.
  final bool phoneFriendly;

  /// Sound files get the video's picture as cover.
  final bool coverPicture;

  final NameStyle nameStyle;

  /// Extra yt-dlp options typed by the person (Advanced). Checked by checkExtraOptions().
  final String extra;

  bool get isPart => from != null || to != null;

  DownloadChoice copyWith({
    SaveKind? kind,
    VideoQuality? quality,
    AudioFormat? audioFormat,
    AudioSize? audioSize,
    bool? wholeList,
    String? items,
    Duration? Function()? from,
    Duration? Function()? to,
    Subtitles? subtitles,
    String? subtitleLangs,
    int? speedLimitKb,
    bool? phoneFriendly,
    bool? coverPicture,
    NameStyle? nameStyle,
    String? extra,
  }) => DownloadChoice(
    kind: kind ?? this.kind,
    quality: quality ?? this.quality,
    audioFormat: audioFormat ?? this.audioFormat,
    audioSize: audioSize ?? this.audioSize,
    wholeList: wholeList ?? this.wholeList,
    items: items ?? this.items,
    from: from == null ? this.from : from(),
    to: to == null ? this.to : to(),
    subtitles: subtitles ?? this.subtitles,
    subtitleLangs: subtitleLangs ?? this.subtitleLangs,
    speedLimitKb: speedLimitKb ?? this.speedLimitKb,
    phoneFriendly: phoneFriendly ?? this.phoneFriendly,
    coverPicture: coverPicture ?? this.coverPicture,
    nameStyle: nameStyle ?? this.nameStyle,
    extra: extra ?? this.extra,
  );

  /// Short words for the download list: "720p video", "Sound only (M4A)".
  String get summary => kind == SaveKind.audio ? 'Sound only (${audioFormat.label})' : '${quality.label} video';
}

final RegExp _itemsRe = RegExp(r'^\s*(-?\d*\s*(?:[-:]\s*-?\d*)?)(\s*,\s*-?\d*\s*(?:[-:]\s*-?\d*)?)*\s*$');

/// Null when [items] is fine ("", "1-5", "1,3,7", "10-", "-3" = last three); else a reason in plain words.
String? itemsProblem(String items) {
  final t = items.trim();
  if (t.isEmpty) return null;
  if (!_itemsRe.hasMatch(t) || !RegExp(r'\d').hasMatch(t)) return 'Use numbers like 1-5, 8, 10-';
  for (final part in t.split(',')) {
    final m = RegExp(r'^\s*(\d+)\s*[-:]\s*(\d+)\s*$').firstMatch(part);
    if (m != null && int.parse(m.group(1)!) > int.parse(m.group(2)!)) return 'The first number must be the smaller one';
  }
  return null;
}

/// yt-dlp "-I" form of [items]: "1-5" → "1:5", "10-" → "10:", "-3" → "-3:" (the last three).
String itemsForYtDlp(String items) => items
    .split(',')
    .map((p) => p.trim())
    .where((p) => p.isNotEmpty)
    .map((p) {
      if (RegExp(r'^-\d+$').hasMatch(p)) return '$p:';
      return p.replaceAll(RegExp(r'\s*-\s*'), ':');
    })
    .join(',');

/// "1:05:09" for a time; "" for null.
String clockOf(Duration? d) {
  if (d == null) return '';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  return '${h > 0 ? '$h:' : ''}$mm:${s.toString().padLeft(2, '0')}';
}

/// Reads "1:05:09", "65:09", "5:9", "90" (seconds) or "1.05.09"; null when it isn't a time.
Duration? parseClock(String text) {
  final t = text.trim().replaceAll('.', ':');
  if (t.isEmpty || !RegExp(r'^\d{1,3}(:\d{1,2}){0,2}$').hasMatch(t)) return null;
  final parts = t.split(':').map(int.parse).toList();
  var seconds = 0;
  for (final p in parts) {
    seconds = seconds * 60 + p;
  }
  if (parts.length > 1 && parts.skip(1).any((p) => p > 59)) return null;
  return Duration(seconds: seconds);
}
