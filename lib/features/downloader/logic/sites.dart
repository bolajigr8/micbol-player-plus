/// MICBOL Player Plus (D-40): which website a link belongs to, and what kind of link it is. Pure Dart (unit-tested).
///
/// yt-dlp knows well over a thousand sites; the ones here get a name, a picture letter, tips and their own fixes.
/// Any other link is tried as "Other site" — yt-dlp decides.
library;

enum SiteId {
  auto,
  youtube,
  facebook,
  instagram,
  tiktok,
  x,
  reddit,
  vimeo,
  twitch,
  dailymotion,
  soundcloud,
  threads,
  linkedin,
  pinterest,
  snapchat,
  telegram,
  bilibili,
  rumble,
  audiomack,
  mixcloud,
  bandcamp,
  other,
}

/// What a site is like for downloading.
class Site {
  const Site(
    this.id,
    this.name,
    this.hosts, {
    this.playlists = false,
    this.loginOften = false,
    this.soundSite = false,
    this.shortVideos = false,
    this.example = '',
  });

  final SiteId id;
  final String name;

  /// Host names (and their sub-domains) that belong to the site.
  final List<String> hosts;

  /// Has lists / channels / albums that can be downloaded in one go.
  final bool playlists;

  /// Many of its posts can only be seen after logging in (the app can't log in).
  final bool loginOften;

  /// A music / sound site: "sound only" is the natural choice.
  final bool soundSite;

  /// Mostly short videos (reels, shorts, clips).
  final bool shortVideos;

  /// An example link, shown when the site is chosen by hand.
  final String example;
}

const List<Site> sites = [
  Site(
    SiteId.youtube,
    'YouTube',
    ['youtube.com', 'youtu.be', 'youtube-nocookie.com', 'youtubekids.com'],
    playlists: true,
    example: 'https://youtu.be/…  or  https://www.youtube.com/playlist?list=…',
  ),
  Site(
    SiteId.facebook,
    'Facebook',
    ['facebook.com', 'fb.watch', 'fb.com', 'fb.gg'],
    loginOften: true,
    example: 'https://www.facebook.com/share/v/…',
  ),
  Site(
    SiteId.instagram,
    'Instagram',
    ['instagram.com', 'instagr.am'],
    loginOften: true,
    shortVideos: true,
    example: 'https://www.instagram.com/reel/…',
  ),
  Site(SiteId.tiktok, 'TikTok', ['tiktok.com'], shortVideos: true, example: 'https://vm.tiktok.com/…'),
  Site(SiteId.x, 'X (Twitter)', [
    'x.com',
    'twitter.com',
    'fxtwitter.com',
    'vxtwitter.com',
  ], example: 'https://x.com/…/status/…'),
  Site(SiteId.reddit, 'Reddit', ['reddit.com', 'redd.it'], example: 'https://www.reddit.com/r/…/comments/…'),
  Site(SiteId.vimeo, 'Vimeo', ['vimeo.com'], playlists: true, example: 'https://vimeo.com/…'),
  Site(SiteId.twitch, 'Twitch', ['twitch.tv'], example: 'https://www.twitch.tv/videos/…'),
  Site(SiteId.dailymotion, 'Dailymotion', ['dailymotion.com', 'dai.ly'], playlists: true, example: 'https://dai.ly/…'),
  Site(
    SiteId.soundcloud,
    'SoundCloud',
    ['soundcloud.com'],
    playlists: true,
    soundSite: true,
    example: 'https://soundcloud.com/…',
  ),
  Site(
    SiteId.threads,
    'Threads',
    ['threads.net', 'threads.com'],
    loginOften: true,
    example: 'https://www.threads.net/@…',
  ),
  Site(SiteId.linkedin, 'LinkedIn', ['linkedin.com'], loginOften: true, example: 'https://www.linkedin.com/posts/…'),
  Site(SiteId.pinterest, 'Pinterest', ['pinterest.com', 'pin.it'], example: 'https://pin.it/…'),
  Site(
    SiteId.snapchat,
    'Snapchat',
    ['snapchat.com'],
    shortVideos: true,
    example: 'https://www.snapchat.com/spotlight/…',
  ),
  Site(SiteId.telegram, 'Telegram', ['t.me', 'telegram.me'], example: 'https://t.me/channel/123'),
  Site(
    SiteId.bilibili,
    'Bilibili',
    ['bilibili.com', 'b23.tv'],
    playlists: true,
    example: 'https://www.bilibili.com/video/…',
  ),
  Site(SiteId.rumble, 'Rumble', ['rumble.com'], example: 'https://rumble.com/…'),
  Site(
    SiteId.audiomack,
    'Audiomack',
    ['audiomack.com'],
    playlists: true,
    soundSite: true,
    example: 'https://audiomack.com/…',
  ),
  Site(SiteId.mixcloud, 'Mixcloud', ['mixcloud.com'], soundSite: true, example: 'https://www.mixcloud.com/…'),
  Site(
    SiteId.bandcamp,
    'Bandcamp',
    ['bandcamp.com'],
    playlists: true,
    soundSite: true,
    example: 'https://….bandcamp.com/album/…',
  ),
];

const Site otherSite = Site(SiteId.other, 'Other site', [], playlists: true, example: 'https://…');

/// The sites shown first in the chooser (the rest under "More").
const List<SiteId> mainSites = [SiteId.youtube, SiteId.facebook, SiteId.instagram, SiteId.tiktok, SiteId.x];

Site siteOf(SiteId id) => sites.firstWhere((s) => s.id == id, orElse: () => otherSite);

/// What kind of link it is.
enum LinkKind {
  /// One video or song.
  single,

  /// A list / album / set.
  playlist,

  /// One video that is inside a list (YouTube "watch?v=…&list=…"): ask "this video" or "whole list".
  videoInList,

  /// All videos of a channel or page.
  channel,
}

/// A link found in what was pasted or shared.
class FoundLink {
  const FoundLink({required this.url, required this.site, required this.kind, this.endlessMix = false});

  /// Cleaned link (tracking parts removed).
  final String url;
  final Site site;
  final LinkKind kind;

  /// A YouTube "Mix" (list id RD…): never ends, so only the first part is taken.
  final bool endlessMix;

  bool get hasList => kind != LinkKind.single;
}

final RegExp _linkRe = RegExp(r'''(?:https?://|www\.)[^\s<>"'`]+''', caseSensitive: false);

/// Short links people share without "https://", e.g. "youtu.be/abc" or "fb.watch/xyz".
final RegExp _bareRe = RegExp(
  r'''(?<![\w@./])(?:[a-z0-9-]+\.)*(?:youtu\.be|youtube\.com|fb\.watch|facebook\.com|instagram\.com|tiktok\.com|x\.com|twitter\.com|vimeo\.com|t\.me)/[^\s<>"'`]+''',
  caseSensitive: false,
);

/// Every link in [text] (a shared message often is "Title https://youtu.be/…"), cleaned, without repeats.
List<FoundLink> findLinks(String text) {
  final raw = <String>[
    for (final m in _linkRe.allMatches(text)) m.group(0)!,
    for (final m in _bareRe.allMatches(text)) m.group(0)!,
  ];
  final seen = <String>{};
  final out = <FoundLink>[];
  for (var r in raw) {
    r = r.replaceAll(RegExp(r'''[.,;:!?)\]}>'"…]+$'''), '');
    if (!r.toLowerCase().startsWith('http')) r = 'https://$r';
    final found = readLink(r);
    if (found != null && seen.add(found.url)) out.add(found);
  }
  return out;
}

/// The first link in [text], or null.
FoundLink? firstLink(String text) {
  final all = findLinks(text);
  return all.isEmpty ? null : all.first;
}

String _bareHost(String host) {
  var h = host.toLowerCase();
  for (final p in const ['www.', 'm.', 'mobile.', 'web.', 'touch.', 'mbasic.', 'music.', 'vm.', 'vt.', 'on.']) {
    if (h.startsWith(p) && h.length > p.length + 3) h = h.substring(p.length);
  }
  return h;
}

bool _hostIs(String host, String domain) => host == domain || host.endsWith('.$domain');

/// The site of a host name.
Site detectSite(String host) {
  final h = _bareHost(host);
  for (final s in sites) {
    if (s.hosts.any((d) => _hostIs(h, d))) return s;
  }
  return otherSite;
}

/// Parameters that only track who shared what. Removing them gives a cleaner, more reliable link.
const Set<String> _tracking = {
  'si',
  'feature',
  'pp',
  'igsh',
  'igshid',
  'mibextid',
  'fbclid',
  'gclid',
  'rdid',
  'share_url',
  'ref',
  'ref_src',
  'ref_url',
  'is_from_webapp',
  'sender_device',
  'sender_web_id',
  'web_id',
  '_r',
  '_t',
  'utm_source',
  'utm_medium',
  'utm_campaign',
  'utm_content',
  'utm_term',
  'utm_name',
  'ab_channel',
  'embeds_referring_euri',
  'source_ve_path',
};

/// Reads one link. Null when it isn't a web address.
FoundLink? readLink(String text) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty || !uri.host.contains('.')) {
    return null;
  }
  final site = detectSite(uri.host);
  final query = Map<String, String>.of(uri.queryParameters)
    ..removeWhere((k, _) => _tracking.contains(k.toLowerCase()) || k.toLowerCase().startsWith('utm_'));
  // X / Twitter: "s" and "t" are only share tracking there (on YouTube "t" is the start time — kept).
  if (site.id == SiteId.x) query.removeWhere((k, _) => k == 's' || k == 't');
  var host = uri.host.toLowerCase();
  // Mobile pages → the normal page (yt-dlp knows those best).
  if (site.id == SiteId.youtube && (host == 'm.youtube.com' || host == 'music.youtube.com')) host = 'www.youtube.com';
  if (site.id == SiteId.facebook &&
      const {'m.facebook.com', 'web.facebook.com', 'mbasic.facebook.com', 'touch.facebook.com'}.contains(host)) {
    host = 'www.facebook.com';
  }
  if (site.id == SiteId.x && (host == 'mobile.twitter.com' || host == 'mobile.x.com')) host = 'x.com';
  final clean = uri.replace(
    scheme: 'https',
    host: host,
    // An empty map would keep the old query: "" removes it (the "?" left behind is cut below).
    query: query.isEmpty ? '' : null,
    queryParameters: query.isEmpty ? null : query,
    fragment: uri.fragment.isEmpty ? null : uri.fragment,
  );
  var url = clean.toString();
  if (query.isEmpty && url.endsWith('?')) url = url.substring(0, url.length - 1);
  final kind = _kindOf(site, clean, query);
  final list = query['list'] ?? '';
  return FoundLink(
    url: url,
    site: site,
    kind: kind,
    endlessMix: site.id == SiteId.youtube && (list.startsWith('RD') || list.startsWith('UL')),
  );
}

LinkKind _kindOf(Site site, Uri uri, Map<String, String> query) {
  final path = uri.path.toLowerCase();
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  switch (site.id) {
    case SiteId.youtube:
      final hasList = (query['list'] ?? '').isNotEmpty;
      final hasVideo =
          (query['v'] ?? '').isNotEmpty ||
          uri.host.contains('youtu.be') ||
          path.startsWith('/shorts/') ||
          path.startsWith('/live/') ||
          path.startsWith('/embed/');
      if (hasList && hasVideo) return LinkKind.videoInList;
      if (hasList || path.startsWith('/playlist')) return LinkKind.playlist;
      if (hasVideo || path.startsWith('/watch')) return LinkKind.single;
      if (parts.isNotEmpty &&
          (parts.first.startsWith('@') || const {'channel', 'c', 'user'}.contains(parts.first.toLowerCase()))) {
        return LinkKind.channel;
      }
      return LinkKind.single;
    case SiteId.soundcloud:
      return path.contains('/sets/') ? LinkKind.playlist : (parts.length == 1 ? LinkKind.channel : LinkKind.single);
    case SiteId.bandcamp:
    case SiteId.audiomack:
      return path.contains('/album/') || path.contains('/playlist') ? LinkKind.playlist : LinkKind.single;
    case SiteId.vimeo:
      return path.contains('/showcase/') || path.contains('/album/') || path.contains('/channels/')
          ? LinkKind.playlist
          : LinkKind.single;
    case SiteId.dailymotion:
    case SiteId.bilibili:
      return path.contains('/playlist') ? LinkKind.playlist : LinkKind.single;
    default:
      return LinkKind.single;
  }
}

/// A short, stable name for a link + choice (resume a stopped download into the same work folder).
String workKeyOf(String text) {
  // FNV-1a, 64 bit, as hex: same text → same key on every phone.
  var hash = 0xcbf29ce484222325;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash *= 0x100000001b3; // wraps at 64 bits
  }
  return 'k${hash.toUnsigned(64).toRadixString(16)}';
}
