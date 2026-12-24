/// MICBOL Player Plus (D-40): what yt-dlp says about a link (`yt-dlp -J --flat-playlist`), and size estimates.
/// Pure Dart. Every field is optional: sites give very different information.
library;

import 'dart:convert';

import 'download_choice.dart';

class FormatInfo {
  const FormatInfo({
    required this.id,
    this.ext = '',
    this.height,
    this.vcodec = 'none',
    this.acodec = 'none',
    this.filesize,
    this.tbr,
    this.abr,
    this.vbr,
  });

  factory FormatInfo.fromJson(Map<String, Object?> j) => FormatInfo(
    id: '${j['format_id'] ?? ''}',
    ext: '${j['ext'] ?? ''}',
    height: _int(j['height']),
    // Unknown codec (null) stays "" — only "none" means the stream is missing.
    vcodec: '${j['vcodec'] ?? ''}',
    acodec: '${j['acodec'] ?? ''}',
    filesize: _int(j['filesize']) ?? _int(j['filesize_approx']),
    tbr: _num(j['tbr']),
    abr: _num(j['abr']),
    vbr: _num(j['vbr']),
  );

  final String id;
  final String ext;
  final int? height;
  final String vcodec;
  final String acodec;

  /// Bytes (exact or yt-dlp's guess).
  final int? filesize;

  /// kbit/s: total, audio, video.
  final double? tbr;
  final double? abr;
  final double? vbr;

  bool get hasVideo => vcodec != 'none' && ((height ?? 0) > 0 || vcodec.isNotEmpty);
  bool get hasAudio => acodec != 'none';
  bool get videoOnly => hasVideo && !hasAudio;
  bool get audioOnly => hasAudio && !hasVideo;
  bool get isH264 => vcodec.startsWith('avc') || vcodec.startsWith('h264');
  bool get isAac => acodec.startsWith('mp4a') || acodec == 'aac';

  /// Bytes for [seconds] of this format.
  int? bytesFor(double seconds) {
    if (filesize != null && filesize! > 0) return filesize;
    final rate = tbr ?? ((vbr ?? 0) + (abr ?? 0));
    if (rate <= 0 || seconds <= 0) return null;
    return (rate * 1000 / 8 * seconds).round();
  }
}

class EntryInfo {
  const EntryInfo({required this.id, required this.title, this.duration, this.url, this.unavailable = false});

  factory EntryInfo.fromJson(Map<String, Object?> j) {
    final title = '${j['title'] ?? ''}'.trim();
    return EntryInfo(
      id: '${j['id'] ?? ''}',
      title: title,
      duration: _num(j['duration']),
      url: j['url'] as String? ?? j['webpage_url'] as String?,
      unavailable: title == '[Private video]' || title == '[Deleted video]' || j['availability'] == 'private',
    );
  }

  final String id;
  final String title;
  final double? duration;
  final String? url;

  /// Private / deleted items of a list (they are skipped).
  final bool unavailable;
}

enum LiveState { none, live, upcoming, wasLive }

class MediaInfo {
  const MediaInfo({
    required this.title,
    this.id = '',
    this.uploader,
    this.duration,
    this.thumbnail,
    this.isList = false,
    this.entries = const [],
    this.listCount,
    this.formats = const [],
    this.live = LiveState.none,
    this.availability,
    this.ageLimit = 0,
    this.extractor = '',
    this.webpageUrl,
    this.startsAt,
  });

  factory MediaInfo.fromJson(Map<String, Object?> j) {
    final type = j['_type'];
    final rawEntries = j['entries'];
    final entries = <EntryInfo>[
      if (rawEntries is List)
        for (final e in rawEntries)
          if (e is Map) EntryInfo.fromJson(e.cast<String, Object?>()),
    ];
    final rawFormats = j['formats'];
    final formats = <FormatInfo>[
      if (rawFormats is List)
        for (final f in rawFormats)
          if (f is Map) FormatInfo.fromJson(f.cast<String, Object?>()),
    ];
    var thumb = j['thumbnail'] as String?;
    final thumbs = j['thumbnails'];
    if (thumb == null && thumbs is List && thumbs.isNotEmpty && thumbs.last is Map) {
      thumb = (thumbs.last as Map)['url'] as String?;
    }
    final liveStatus = '${j['live_status'] ?? ''}';
    final live = switch (liveStatus) {
      'is_live' => LiveState.live,
      'is_upcoming' => LiveState.upcoming,
      'was_live' || 'post_live' => LiveState.wasLive,
      _ => j['is_live'] == true ? LiveState.live : LiveState.none,
    };
    final release = _int(j['release_timestamp']);
    final title = '${j['title'] ?? j['fulltitle'] ?? ''}'.trim();
    return MediaInfo(
      title: title.isEmpty ? '${j['id'] ?? 'Video'}' : title,
      id: '${j['id'] ?? ''}',
      uploader: (j['uploader'] ?? j['channel'] ?? j['creator'] ?? j['playlist_uploader']) as String?,
      duration: _num(j['duration']),
      thumbnail: thumb,
      isList: type == 'playlist' || (rawEntries is List && formats.isEmpty),
      entries: entries,
      listCount: _int(j['playlist_count']) ?? (entries.isEmpty ? null : entries.length),
      formats: formats,
      live: live,
      availability: j['availability'] as String?,
      ageLimit: _int(j['age_limit']) ?? 0,
      extractor: '${j['extractor_key'] ?? j['extractor'] ?? ''}',
      webpageUrl: j['webpage_url'] as String?,
      startsAt: release == null ? null : DateTime.fromMillisecondsSinceEpoch(release * 1000),
    );
  }

  /// Reads yt-dlp's JSON output. yt-dlp may print a warning line before the JSON: the last JSON line is used.
  static MediaInfo? tryParse(String out) {
    final lines = out.split('\n').map((l) => l.trim()).where((l) => l.startsWith('{')).toList();
    for (final line in lines.reversed) {
      try {
        final j = jsonDecode(line);
        if (j is Map) return MediaInfo.fromJson(j.cast<String, Object?>());
      } on FormatException {
        // not this line
      }
    }
    try {
      final j = jsonDecode(out.trim());
      if (j is Map) return MediaInfo.fromJson(j.cast<String, Object?>());
    } on FormatException {
      // nothing usable
    }
    return null;
  }

  final String title;
  final String id;
  final String? uploader;

  /// Seconds.
  final double? duration;
  final String? thumbnail;
  final bool isList;
  final List<EntryInfo> entries;
  final int? listCount;
  final List<FormatInfo> formats;
  final LiveState live;

  /// yt-dlp: public, unlisted, private, needs_auth, premium_only, subscriber_only.
  final String? availability;
  final int ageLimit;
  final String extractor;
  final String? webpageUrl;

  /// An upcoming premiere / live: when it starts.
  final DateTime? startsAt;

  /// Seconds of all (available) items of a list.
  double get listSeconds => entries.where((e) => !e.unavailable).fold(0, (sum, e) => sum + (e.duration ?? 0));

  int get unavailableCount => entries.where((e) => e.unavailable).length;

  /// Picture sizes the video really has, biggest first (empty when unknown, e.g. a list).
  List<int> get heights {
    final hs = {
      for (final f in formats)
        if (f.hasVideo && (f.height ?? 0) > 0) f.height!,
    }.toList()..sort();
    return hs.reversed.toList();
  }

  /// The qualities worth offering: only sizes that exist (plus Best / Smallest).
  List<VideoQuality> get offeredQualities {
    final hs = heights;
    if (hs.isEmpty) {
      return const [VideoQuality.best, VideoQuality.p1080, VideoQuality.p720, VideoQuality.p480, VideoQuality.p360];
    }
    final out = <VideoQuality>[VideoQuality.best];
    for (final q in VideoQuality.values) {
      final h = q.height;
      if (h == null) continue;
      // Offer a size when the video has it or something bigger (yt-dlp then takes the nearest below).
      if (hs.first >= h && hs.any((x) => x <= h)) out.add(q);
    }
    if (out.length <= 2 && hs.length > 1) out.add(VideoQuality.smallest);
    return out;
  }
}

int? _int(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
double? _num(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// Typical kbit/s when a site gives no sizes (lists, some sites): picture height → video rate.
const Map<int, double> _typicalVideoKbps = {
  2160: 16000,
  1440: 9000,
  1080: 4000,
  720: 2200,
  480: 1100,
  360: 650,
  240: 380,
  144: 200,
};

double _typicalKbpsFor(int? height) {
  if (height == null) return _typicalVideoKbps[720]!;
  for (final e in _typicalVideoKbps.entries) {
    if (height >= e.key) return e.value;
  }
  return 200;
}

double audioKbpsOf(DownloadChoice c) => switch (c.audioFormat) {
  AudioFormat.mp3 => c.audioSize == AudioSize.small ? 64 : 192,
  _ => c.audioSize == AudioSize.small ? 64 : 130,
};

/// Seconds that will be downloaded (a part, or the whole), or null when unknown.
double? secondsFor(MediaInfo info, DownloadChoice c) {
  final whole = info.isList || c.wholeList ? info.listSeconds : (info.duration ?? 0);
  if (whole <= 0) return null;
  if (!c.isPart || info.isList) return whole;
  final from = (c.from?.inSeconds ?? 0).toDouble();
  final to = (c.to?.inSeconds.toDouble() ?? whole).clamp(0, whole).toDouble();
  return (to - from).clamp(1, whole).toDouble();
}

/// About how many bytes [c] downloads from [info]; null when it can't be told.
int? estimateBytes(MediaInfo info, DownloadChoice c) {
  final seconds = secondsFor(info, c);
  if (seconds == null) return null;
  final share = info.duration != null && info.duration! > 0 && !info.isList && !c.wholeList
      ? seconds / info.duration!
      : 1.0;
  if (c.kind == SaveKind.audio) {
    // Re-encoded formats follow the chosen rate; "original" / M4A from the site's own sound.
    final audio = _bestAudio(info.formats, preferAac: c.audioFormat == AudioFormat.m4a);
    if (audio != null && c.audioFormat != AudioFormat.mp3 && c.audioSize == AudioSize.best && !info.isList) {
      final b = audio.bytesFor(info.duration ?? seconds);
      if (b != null) return (b * share).round();
    }
    return (audioKbpsOf(c) * 1000 / 8 * seconds).round();
  }
  if (info.formats.isEmpty || info.isList || c.wholeList) {
    final h = c.quality == VideoQuality.smallest ? 240 : c.quality.height;
    return ((_typicalKbpsFor(h) + 128) * 1000 / 8 * seconds).round();
  }
  final pick = pickFormats(info, c);
  if (pick == null) return null;
  final total = pick.fold<int?>(0, (sum, f) {
    final b = f.bytesFor(info.duration ?? seconds);
    return sum == null || b == null ? null : sum + b;
  });
  if (total == null || total <= 0) {
    final h = pick.first.height;
    return ((_typicalKbpsFor(h) + 128) * 1000 / 8 * seconds).round();
  }
  return (total * share).round();
}

FormatInfo? _bestAudio(List<FormatInfo> formats, {bool preferAac = true}) {
  final audios = formats.where((f) => f.audioOnly).toList();
  if (audios.isEmpty) return null;
  double rate(FormatInfo f) => f.abr ?? f.tbr ?? 0;
  audios.sort((a, b) {
    if (preferAac && a.isAac != b.isAac) return a.isAac ? -1 : 1;
    return rate(b).compareTo(rate(a));
  });
  return audios.first;
}

/// Roughly the formats yt-dlp will choose for [c] (for the size shown on the button), or null.
List<FormatInfo>? pickFormats(MediaInfo info, DownloadChoice c) {
  final videos = info.formats.where((f) => f.hasVideo).toList();
  if (videos.isEmpty) return null;
  final limit = c.quality.height;
  List<FormatInfo> fit = limit == null ? videos : videos.where((f) => (f.height ?? 0) <= limit).toList();
  if (fit.isEmpty) fit = videos; // only bigger sizes exist: yt-dlp takes the nearest
  int score(FormatInfo f) => f.height ?? 0;
  fit.sort((a, b) {
    final byHeight = c.quality == VideoQuality.smallest ? score(a).compareTo(score(b)) : score(b).compareTo(score(a));
    if (byHeight != 0) return byHeight;
    if (c.phoneFriendly && a.isH264 != b.isH264) return a.isH264 ? -1 : 1;
    return (a.tbr ?? 0).compareTo(b.tbr ?? 0);
  });
  final video = fit.first;
  if (video.hasAudio) return [video];
  final audio = _bestAudio(info.formats, preferAac: c.phoneFriendly);
  return audio == null ? [video] : [video, audio];
}

/// "85 MB", "1.2 GB", "640 KB".
String sizeLabel(int bytes) {
  const kb = 1024;
  const mb = kb * 1024;
  const gb = mb * 1024;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(bytes >= 10 * gb ? 0 : 1)} GB';
  if (bytes >= mb) return '${(bytes / mb).round()} MB';
  return '${(bytes / kb).ceil().clamp(1, 1023)} KB';
}
