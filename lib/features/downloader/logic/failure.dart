/// MICBOL Player Plus (D-40): why a yt-dlp run failed, and what to try next. Pure Dart (unit-tested).
///
/// yt-dlp fails for many reasons that are not the person's fault (YouTube's checks, an old yt-dlp, a format that
/// suddenly is missing, a network hiccup). The app reads the message, fixes what it can by itself and only then
/// explains in plain words.
library;

enum FailureKind {
  network,
  tooManyRequests,
  botCheck,
  forbidden,
  formatMissing,
  mergeFailed,
  subtitles,
  thumbnail,
  outdated,
  unsupported,
  private,
  loginNeeded,

  /// "The web client only works when logged-in" (Vimeo, 2026): another client of the site may still work.
  clientNeedsLogin,
  ageLimit,
  geoBlocked,
  removed,
  live,
  upcoming,
  membersOnly,
  paid,
  drm,
  storageFull,
  cancelled,
  nothing,
  notReady,
  unknown;

  /// Nothing the app can do: say why and stop.
  bool get isFinal => const {
    unsupported,
    private,
    loginNeeded,
    ageLimit,
    geoBlocked,
    removed,
    live,
    upcoming,
    membersOnly,
    paid,
    drm,
    storageFull,
    cancelled,
  }.contains(this);
}

bool _any(String text, List<String> needles) => needles.any(text.contains);

/// The "ERROR:" lines of yt-dlp's output (its warnings often mention things that are not the problem); all of it
/// when there is no such line.
String errorPart(String? message) {
  final text = message ?? '';
  final errors = text.split('\n').where((l) => l.trimLeft().toUpperCase().startsWith('ERROR')).toList();
  return errors.isEmpty ? text : errors.join('\n');
}

/// Reads a failure from the channel's error [code] and yt-dlp's [message] (its stderr).
FailureKind classifyFailure(String code, String? message) {
  if (code == 'cancelled') return FailureKind.cancelled;
  if (code == 'storage_full') return FailureKind.storageFull;
  if (code == 'nothing') return FailureKind.nothing;
  final m = errorPart(message).toLowerCase().replaceAll('’', "'");
  if (code == 'not_ready' || m.contains('failed to initialize')) return FailureKind.notReady;
  if (_any(m, ['no space left', 'enospc', 'disk full'])) return FailureKind.storageFull;
  if (m.contains('unsupported url')) return FailureKind.unsupported;
  // A text / picture post: there is no video to download.
  if (_any(m, ['no video could be found', 'there\'s no video', 'no video in this', 'does not contain a video'])) {
    return FailureKind.unsupported;
  }
  // Problems with extras first: the video itself would download.
  if (_any(m, ['subtitles', 'subtitle'])) return FailureKind.subtitles;
  if (_any(m, ['embedthumbnail', 'thumbnail']) && _any(m, ['postprocess', 'error', 'unable'])) {
    return FailureKind.thumbnail;
  }
  if (_any(m, ['not a bot', 'confirm you are not a robot', 'sign in to confirm you'])) {
    if (m.contains('your age')) return FailureKind.ageLimit;
    return FailureKind.botCheck;
  }
  if (_any(m, ['confirm your age', 'age-restricted', 'age restricted', 'inappropriate for some users', 'age_limit'])) {
    return FailureKind.ageLimit;
  }
  if (_any(m, ['members-only', 'members only', 'join this channel', 'subscriber_only'])) return FailureKind.membersOnly;
  if (_any(m, ['private video', 'this video is private', 'video is private', 'is private', 'private account'])) {
    return FailureKind.private;
  }
  if (_any(m, ['requires payment', 'purchase', 'rental', 'premium_only', 'youtube premium', 'paid content'])) {
    return FailureKind.paid;
  }
  if (m.contains('drm')) return FailureKind.drm;
  if (_any(m, [
    'not available in your country',
    'blocked it in your country',
    'geo restrict',
    'geo-restrict',
    'georestrict',
    'from your location',
    'not available in your region',
    'available in your country',
  ])) {
    return FailureKind.geoBlocked;
  }
  if (_any(m, ['premieres in', 'live event will begin', 'is_upcoming', 'scheduled to start', 'upcoming live'])) {
    return FailureKind.upcoming;
  }
  if (_any(m, [
    'client only works when logged-in',
    'client only works when logged in',
    'client requires login',
    'unable to fetch new oauth tokens',
    'previously cached tokens',
  ])) {
    return FailureKind.clientNeedsLogin;
  }
  if (_any(m, ['http error 429', 'too many requests', 'rate-limit reached', 'rate limit'])) {
    // Instagram says "rate-limit reached OR login required": almost always login.
    if (_any(m, ['login required', '--cookies'])) return FailureKind.loginNeeded;
    return FailureKind.tooManyRequests;
  }
  if (_any(m, [
    'login required',
    'log in to',
    'login to view',
    'you need to log in',
    'use --cookies',
    '--cookies-from-browser',
    'requires authentication',
    'authentication required',
    'needs_auth',
    'this content isn\'t available right now',
    'you must be logged in',
    'only available for registered users',
    'restricted video',
  ])) {
    return FailureKind.loginNeeded;
  }
  if (_any(m, ['is live', 'currently live', 'live stream is', 'this live stream', 'is_live'])) return FailureKind.live;
  if (_any(m, [
    'video unavailable',
    'has been removed',
    'no longer available',
    'account associated with this video has been terminated',
    'been terminated',
    'this tweet is unavailable',
    'post is unavailable',
    'has been deleted',
    'http error 404',
    '404: not found',
    'does not exist',
    'this video has been disabled',
  ])) {
    return FailureKind.removed;
  }
  if (_any(m, [
    'requested format is not available',
    'no video formats found',
    'format is not available',
    'no formats',
  ])) {
    return FailureKind.formatMissing;
  }
  if (_any(m, [
    'http error 403',
    'forbidden',
    'unable to download video data',
    'got error: 403',
    'ip address is blocked',
    'not available on this app',
  ])) {
    return FailureKind.forbidden;
  }
  if (_any(m, ['postprocessing', 'conversion failed', 'merging', 'ffmpeg', 'could not write header'])) {
    return FailureKind.mergeFailed;
  }
  if (_any(m, [
    'getaddrinfo',
    'name or service not known',
    'temporary failure in name resolution',
    'failed to resolve',
    'no address associated',
    'timed out',
    'timeout',
    'connection reset',
    'connection aborted',
    'connection refused',
    'network is unreachable',
    'remote end closed',
    'incompleteread',
    'urlopen error',
    'unable to download webpage',
    'unable to download json',
    'ssl',
    'eof occurred',
    'broken pipe',
    'http error 5',
    'giving up after',
  ])) {
    return FailureKind.network;
  }
  if (_any(m, [
    'nsig extraction failed',
    'signature extraction failed',
    'unable to extract',
    'please report this issue',
    'latest version',
    'yt-dlp -u',
    'outdated',
    'no supported javascript runtime',
    'challenge solving failed',
    'unable to parse',
    'keyerror',
    'typeerror',
    'attributeerror',
  ])) {
    return FailureKind.outdated;
  }
  return FailureKind.unknown;
}

/// How the next run is changed to get round a failure.
class Attempt {
  const Attempt({
    this.round = 0,
    this.youtubeClients,
    this.vimeoClient,
    this.vimeoEmbed = false,
    this.simpleFormat = false,
    this.singleFile = false,
    this.noSubtitles = false,
    this.noCover = false,
    this.ipv4 = false,
    this.polite = false,
    this.updateFirst = false,
    this.wait = Duration.zero,
    this.updated = false,
    this.networkTries = 0,
    this.noTools = false,
  });

  final int round;

  /// YouTube: another way of asking (yt-dlp "player_client"), when YouTube refuses the normal one.
  final String? youtubeClients;

  /// Vimeo: its phone apps' way of asking (yt-dlp "vimeo:client"), when the web way wants a login.
  final String? vimeoClient;

  /// Vimeo: ask for the embed address (player.vimeo.com/video/…), which often works without a login.
  final bool vimeoEmbed;

  /// A ready-made single file (no joining of picture + sound).
  final bool simpleFormat;

  /// Whatever single file the site calls best (`-f b`): the last try for "format not available".
  final bool singleFile;
  final bool noSubtitles;
  final bool noCover;

  /// Force IPv4 (some networks have broken IPv6).
  final bool ipv4;

  /// Slower, with pauses between requests (after "too many requests").
  final bool polite;

  /// Update yt-dlp before this run.
  final bool updateFirst;

  /// Wait before this run.
  final Duration wait;

  /// yt-dlp was already updated in this download.
  final bool updated;
  final int networkTries;

  /// The phone can't run the bundled ffmpeg (16 KB memory pages, D-40): no joining, converting, cutting or covers —
  /// one ready-made file, as the site gives it. Kept for every try.
  final bool noTools;

  Attempt next({
    String? youtubeClients,
    String? vimeoClient,
    bool? vimeoEmbed,
    bool? simpleFormat,
    bool? singleFile,
    bool? noSubtitles,
    bool? noCover,
    bool? ipv4,
    bool? polite,
    bool updateFirst = false,
    Duration wait = Duration.zero,
    int? networkTries,
  }) => Attempt(
    round: round + 1,
    youtubeClients: youtubeClients ?? this.youtubeClients,
    vimeoClient: vimeoClient ?? this.vimeoClient,
    vimeoEmbed: vimeoEmbed ?? this.vimeoEmbed,
    simpleFormat: simpleFormat ?? this.simpleFormat,
    singleFile: singleFile ?? this.singleFile,
    noSubtitles: noSubtitles ?? this.noSubtitles,
    noCover: noCover ?? this.noCover,
    ipv4: ipv4 ?? this.ipv4,
    polite: polite ?? this.polite,
    updateFirst: updateFirst,
    wait: wait,
    updated: updated || updateFirst,
    networkTries: networkTries ?? this.networkTries,
    noTools: noTools,
  );
}

/// YouTube clients tried one after the other when YouTube refuses (names known to yt-dlp; unknown names are only
/// skipped by yt-dlp with a warning, so an old name never breaks a run).
const List<String> youtubeClientLadder = ['default,tv,web_safari', 'android_vr,ios', 'mweb,tv_simply', 'android'];

/// Vimeo clients tried (after the embed address) when Vimeo says its web client needs a login. yt-dlp 2026 knows
/// "android" and "web" (the normal one).
const List<String> vimeoClientLadder = ['android'];

/// Most runs for one download (each try can take a while on a slow line).
const int maxRounds = 8;

/// The next try after [kind], or null when it is time to stop and explain.
Attempt? nextAttempt(Attempt now, FailureKind kind, {required bool youtube, bool vimeo = false}) {
  if (kind.isFinal || now.round + 1 >= maxRounds) return null;
  String? nextClient() {
    final i = now.youtubeClients == null ? -1 : youtubeClientLadder.indexOf(now.youtubeClients!);
    return i + 1 < youtubeClientLadder.length ? youtubeClientLadder[i + 1] : null;
  }

  switch (kind) {
    case FailureKind.clientNeedsLogin:
      if (vimeo && !now.vimeoEmbed) return now.next(vimeoEmbed: true);
      if (vimeo) {
        final i = now.vimeoClient == null ? -1 : vimeoClientLadder.indexOf(now.vimeoClient!);
        if (i + 1 < vimeoClientLadder.length) return now.next(vimeoClient: vimeoClientLadder[i + 1]);
      }
      if (youtube && nextClient() != null) return now.next(youtubeClients: nextClient());
      return now.updated ? null : now.next(updateFirst: true);
    case FailureKind.network:
      if (now.networkTries >= 3) return now.ipv4 ? null : now.next(ipv4: true, networkTries: 0);
      // --continue picks up where it stopped.
      return now.next(
        networkTries: now.networkTries + 1,
        wait: Duration(seconds: 5 * (now.networkTries + 1)),
      );
    case FailureKind.tooManyRequests:
      if (now.polite) return youtube && nextClient() != null ? now.next(youtubeClients: nextClient()) : null;
      return now.next(polite: true, wait: const Duration(seconds: 45));
    case FailureKind.subtitles:
      return now.noSubtitles ? null : now.next(noSubtitles: true);
    case FailureKind.thumbnail:
      return now.noCover ? null : now.next(noCover: true);
    case FailureKind.outdated:
    case FailureKind.notReady:
      if (!now.updated) return now.next(updateFirst: true);
      if (youtube && nextClient() != null) return now.next(youtubeClients: nextClient());
      return now.simpleFormat ? null : now.next(simpleFormat: true);
    case FailureKind.botCheck:
    case FailureKind.forbidden:
      if (youtube) {
        final client = nextClient();
        if (client != null) return now.next(youtubeClients: client);
        if (!now.updated) return now.next(updateFirst: true);
        return null;
      }
      if (!now.simpleFormat) return now.next(simpleFormat: true);
      if (!now.ipv4) return now.next(ipv4: true);
      return now.updated ? null : now.next(updateFirst: true);
    case FailureKind.formatMissing:
      if (!now.simpleFormat) return now.next(simpleFormat: true);
      if (!now.singleFile) return now.next(singleFile: true);
      if (youtube && nextClient() != null) return now.next(youtubeClients: nextClient());
      return now.updated ? null : now.next(updateFirst: true);
    case FailureKind.mergeFailed:
      if (!now.simpleFormat) return now.next(simpleFormat: true, noCover: true);
      return now.singleFile ? null : now.next(singleFile: true);
    case FailureKind.nothing:
      return now.singleFile ? null : now.next(singleFile: true);
    case FailureKind.unknown:
      if (!now.updated) return now.next(updateFirst: true);
      if (!now.simpleFormat) return now.next(simpleFormat: true);
      return youtube && nextClient() != null ? now.next(youtubeClients: nextClient()) : null;
    default:
      return null;
  }
}
