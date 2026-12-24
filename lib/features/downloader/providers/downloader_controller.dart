import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/platform_providers.dart';
import '../../../core/services/storage_service.dart';
import '../data/downloader_channel.dart';
import '../logic/advice.dart';
import '../logic/command_builder.dart';
import '../logic/download_choice.dart';
import '../logic/failure.dart';
import '../logic/media_info.dart';
import '../logic/sites.dart';

/// MICBOL Player Plus (D-40): the downloader channel. Tests replace it.
final downloaderChannelProvider = Provider<DownloaderChannel>(
  (ref) => NativeDownloaderChannel(ref.watch(jobStreamsProvider)),
);

/// Waiting between tries (tests make it instant).
final downloaderWaitProvider = Provider<Future<void> Function(Duration)>(
  (_) =>
      (d) => Future<void>.delayed(d),
);

/// yt-dlp is updated by itself when it is older than this (YouTube changes often).
const Duration updateEvery = Duration(hours: 24);

enum LookupPhase { idle, preparing, updating, reading, retrying, ready, failed }

class LookupState {
  const LookupState({
    this.input = '',
    this.chosenSite = SiteId.auto,
    this.link,
    this.phase = LookupPhase.idle,
    this.info,
    this.failure,
    this.detail,
    this.advice,
    this.choice = const DownloadChoice(),
    this.siteSwitched = false,
    this.network = Network.unknown,
    this.freeBytes = 1 << 40,
  });

  final String input;

  /// The site picked by hand (auto = the app finds it).
  final SiteId chosenSite;
  final FoundLink? link;
  final LookupPhase phase;
  final MediaInfo? info;
  final FailureKind? failure;

  /// yt-dlp's own words for the failure ("Details").
  final String? detail;
  final Advice? advice;
  final DownloadChoice choice;

  /// A site was picked by hand but the link belongs to another one: the app switched.
  final bool siteSwitched;
  final Network network;
  final int freeBytes;

  bool get busy =>
      const {LookupPhase.preparing, LookupPhase.updating, LookupPhase.reading, LookupPhase.retrying}.contains(phase);

  /// About how many bytes the current choice downloads.
  int? get bytes => info == null ? null : estimateBytes(info!, choice);

  LookupState copyWith({
    String? input,
    SiteId? chosenSite,
    FoundLink? Function()? link,
    LookupPhase? phase,
    MediaInfo? Function()? info,
    FailureKind? Function()? failure,
    String? Function()? detail,
    Advice? Function()? advice,
    DownloadChoice? choice,
    bool? siteSwitched,
    Network? network,
    int? freeBytes,
  }) => LookupState(
    input: input ?? this.input,
    chosenSite: chosenSite ?? this.chosenSite,
    link: link == null ? this.link : link(),
    phase: phase ?? this.phase,
    info: info == null ? this.info : info(),
    failure: failure == null ? this.failure : failure(),
    detail: detail == null ? this.detail : detail(),
    advice: advice == null ? this.advice : advice(),
    choice: choice ?? this.choice,
    siteSwitched: siteSwitched ?? this.siteSwitched,
    network: network ?? this.network,
    freeBytes: freeBytes ?? this.freeBytes,
  );
}

enum JobStatus { queued, running, waiting, done, partly, failed, cancelled }

class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.url,
    required this.title,
    required this.siteName,
    required this.summary,
    required this.at,
    this.link,
    this.choice = const DownloadChoice(),
    this.thumbnail,
    this.folder,
    this.status = JobStatus.queued,
    this.progress = 0,
    this.item = 0,
    this.items = 0,
    this.speed,
    this.eta,
    this.saved = const [],
    this.failure,
    this.detail,
    this.round = 0,
    this.bytes,
  });

  factory DownloadJob.fromJson(Map<String, Object?> j) {
    final files = j['files'];
    return DownloadJob(
      id: '${j['id'] ?? ''}',
      url: '${j['url'] ?? ''}',
      title: '${j['title'] ?? ''}',
      siteName: '${j['site'] ?? ''}',
      summary: '${j['summary'] ?? ''}',
      at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      status: JobStatus.values.asNameMap()[j['status']] ?? JobStatus.done,
      failure: FailureKind.values.asNameMap()[j['failure']],
      saved: [
        if (files is List)
          for (final f in files)
            if (f is Map) SavedDownload.fromMap(f),
      ],
      progress: 1,
      choice: DownloadChoice(
        kind: SaveKind.values.asNameMap()[j['kind']] ?? SaveKind.video,
        quality: VideoQuality.values.asNameMap()[j['quality']] ?? VideoQuality.p720,
        audioFormat: AudioFormat.values.asNameMap()[j['audioFormat']] ?? AudioFormat.m4a,
        wholeList: j['folder'] != null,
      ),
      folder: j['folder'] as String?,
    );
  }

  final String id;
  final String url;
  final String title;
  final String siteName;
  final String summary;
  final DateTime at;

  /// Null for downloads from an earlier day (history): those can be tried again from [url].
  final FoundLink? link;
  final DownloadChoice choice;
  final String? thumbnail;
  final String? folder;
  final JobStatus status;

  /// 0..1 for the whole download (a list counts its items).
  final double progress;
  final int item;
  final int items;
  final String? speed;
  final int? eta;
  final List<SavedDownload> saved;
  final FailureKind? failure;
  final String? detail;

  /// Which try this is (0 = first).
  final int round;
  final int? bytes;

  bool get active => status == JobStatus.queued || status == JobStatus.running || status == JobStatus.waiting;

  DownloadJob copyWith({
    JobStatus? status,
    double? progress,
    int? item,
    int? items,
    String? Function()? speed,
    int? Function()? eta,
    List<SavedDownload>? saved,
    FailureKind? Function()? failure,
    String? Function()? detail,
    int? round,
  }) => DownloadJob(
    id: id,
    url: url,
    title: title,
    siteName: siteName,
    summary: summary,
    at: at,
    link: link,
    choice: choice,
    thumbnail: thumbnail,
    folder: folder,
    bytes: bytes,
    status: status ?? this.status,
    progress: progress ?? this.progress,
    item: item ?? this.item,
    items: items ?? this.items,
    speed: speed == null ? this.speed : speed(),
    eta: eta == null ? this.eta : eta(),
    saved: saved ?? this.saved,
    failure: failure == null ? this.failure : failure(),
    detail: detail == null ? this.detail : detail(),
    round: round ?? this.round,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'url': url,
    'title': title,
    'site': siteName,
    'summary': summary,
    'at': at.millisecondsSinceEpoch,
    'status': status.name,
    'kind': choice.kind.name,
    'quality': choice.quality.name,
    'audioFormat': choice.audioFormat.name,
    if (folder != null) 'folder': folder,
    if (failure != null) 'failure': failure!.name,
    'files': [for (final f in saved) f.toJson()],
  };
}

class DownloaderState {
  const DownloaderState({
    this.lookup = const LookupState(),
    this.jobs = const [],
    this.version,
    this.updating = false,
    this.updateResult,
    this.noTools = false,
  });

  final LookupState lookup;

  /// This phone can't run ffmpeg (16 KB pages): only whole, ready-made files; no MP3, no part of a video.
  final bool noTools;

  /// Newest first: running, waiting, then finished ones (also from earlier days).
  final List<DownloadJob> jobs;

  /// yt-dlp version on the phone.
  final String? version;
  final bool updating;

  /// After "Update now": true = a newer one was installed, false = already the newest, null = not asked / failed.
  final bool? updateResult;

  DownloaderState copyWith({
    LookupState? lookup,
    List<DownloadJob>? jobs,
    String? Function()? version,
    bool? updating,
    bool? Function()? updateResult,
    bool? noTools,
  }) => DownloaderState(
    lookup: lookup ?? this.lookup,
    jobs: jobs ?? this.jobs,
    version: version == null ? this.version : version(),
    updating: updating ?? this.updating,
    updateResult: updateResult == null ? this.updateResult : updateResult(),
    noTools: noTools ?? this.noTools,
  );
}

/// A failed automatic update is tried again after this long.
const Duration autoUpdateRetry = Duration(hours: 1);

/// The automatic update before reading a link waits at most this long (the yt-dlp on the phone is used then).
const Duration autoUpdateLimit = Duration(seconds: 90);

/// Kept in the list between app starts.
const int historySize = 40;

class DownloaderController extends Notifier<DownloaderState> {
  DownloaderChannel get _channel => ref.read(downloaderChannelProvider);
  StorageService get _storage => ref.read(storageServiceProvider);
  Future<void> Function(Duration) get _wait => ref.read(downloaderWaitProvider);

  int _ticket = 0;
  int _counter = 0;
  bool _pumping = false;

  @override
  DownloaderState build() => DownloaderState(
    jobs: _loadHistory(),
    lookup: LookupState(choice: _loadPrefs()),
  );

  // ---- remembered things -------------------------------------------------------------------------------------------

  List<DownloadJob> _loadHistory() {
    try {
      final list = _storage.getStringList(StorageKey.downloadHistory) ?? const [];
      return [for (final s in list) DownloadJob.fromJson((jsonDecode(s) as Map).cast<String, Object?>())];
    } on Object {
      return const [];
    }
  }

  void _saveHistory() {
    final done = state.jobs.where((j) => !j.active).take(historySize);
    unawaited(_storage.setStringList(StorageKey.downloadHistory, [for (final j in done) jsonEncode(j.toJson())]));
  }

  /// The person's own settings (phone-friendly, sound format, subtitles, speed limit, names) stay for next time.
  DownloadChoice _loadPrefs() {
    try {
      final raw = _storage.getString(StorageKey.downloadPrefs);
      if (raw == null) return const DownloadChoice();
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      return DownloadChoice(
        audioFormat: AudioFormat.values.asNameMap()[j['audioFormat']] ?? AudioFormat.m4a,
        audioSize: AudioSize.values.asNameMap()[j['audioSize']] ?? AudioSize.best,
        subtitles: Subtitles.values.asNameMap()[j['subtitles']] ?? Subtitles.off,
        subtitleLangs: j['subtitleLangs'] as String? ?? 'en.*,en',
        speedLimitKb: (j['speedLimitKb'] as num?)?.toInt() ?? 0,
        phoneFriendly: j['phoneFriendly'] as bool? ?? true,
        coverPicture: j['coverPicture'] as bool? ?? true,
        nameStyle: NameStyle.values.asNameMap()[j['nameStyle']] ?? NameStyle.short,
      );
    } on Object {
      return const DownloadChoice();
    }
  }

  void _savePrefs(DownloadChoice c) => unawaited(
    _storage.setString(
      StorageKey.downloadPrefs,
      jsonEncode({
        'audioFormat': c.audioFormat.name,
        'audioSize': c.audioSize.name,
        'subtitles': c.subtitles.name,
        'subtitleLangs': c.subtitleLangs,
        'speedLimitKb': c.speedLimitKb,
        'phoneFriendly': c.phoneFriendly,
        'coverPicture': c.coverPicture,
        'nameStyle': c.nameStyle.name,
      }),
    ),
  );

  // ---- the link ----------------------------------------------------------------------------------------------------

  void setInput(String text) {
    final link = firstLink(text);
    _ticket++; // an older reading is no longer wanted
    state = state.copyWith(
      lookup: state.lookup.copyWith(
        input: text,
        link: () => link,
        phase: LookupPhase.idle,
        info: () => null,
        failure: () => null,
        detail: () => null,
        advice: () => null,
        siteSwitched:
            link != null &&
            state.lookup.chosenSite != SiteId.auto &&
            link.site.id != state.lookup.chosenSite &&
            link.site.id != SiteId.other,
      ),
    );
  }

  void chooseSite(SiteId site) {
    final link = state.lookup.link;
    state = state.copyWith(
      lookup: state.lookup.copyWith(
        chosenSite: site,
        siteSwitched: link != null && site != SiteId.auto && link.site.id != site && link.site.id != SiteId.other,
      ),
    );
  }

  /// A link shared from another app: read it at once.
  Future<void> openShared(String text) async {
    setInput(text);
    if (state.lookup.link != null) await lookup();
  }

  Future<void> _autoUpdate() async {
    final last = _storage.getInt(StorageKey.downloaderUpdatedAt) ?? 0;
    final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(last));
    if (age < updateEvery) return;
    // A failed try (no internet, GitHub busy) is not repeated on every link: again after an hour.
    final failed = _autoUpdateFailedAt;
    if (failed != null && DateTime.now().difference(failed) < autoUpdateRetry) return;
    if (!await _updateQuietly(limit: autoUpdateLimit)) _autoUpdateFailedAt = DateTime.now();
  }

  DateTime? _autoUpdateFailedAt;

  /// [limit]: the automatic update never holds up reading a link for long on a slow line.
  Future<bool> _updateQuietly({Duration? limit}) async {
    try {
      final call = _channel.update();
      final (_, version) = limit == null ? await call : await call.timeout(limit);
      await _storage.setInt(StorageKey.downloaderUpdatedAt, DateTime.now().millisecondsSinceEpoch);
      state = state.copyWith(version: () => version ?? state.version);
      return true;
    } on Object {
      return false; // no internet / GitHub busy: the version on the phone is used
    }
  }

  /// Reads what is behind the link: title, length, picture, sizes, list items. Then recommends a choice.
  Future<void> lookup({bool? wholeList}) async {
    final link = state.lookup.link;
    if (link == null) return;
    final ticket = ++_ticket;
    final list = wholeList ?? (link.kind == LinkKind.playlist || link.kind == LinkKind.channel);
    bool current() => ticket == _ticket;
    void phase(LookupPhase p) {
      if (current()) state = state.copyWith(lookup: state.lookup.copyWith(phase: p));
    }

    state = state.copyWith(
      lookup: state.lookup.copyWith(
        phase: LookupPhase.preparing,
        info: () => null,
        failure: () => null,
        detail: () => null,
        advice: () => null,
        choice: state.lookup.choice.copyWith(wholeList: list),
      ),
    );
    try {
      final version = await _channel.prepare();
      state = state.copyWith(version: () => version);
    } on DownloaderError catch (e) {
      if (current()) _lookupFailed(FailureKind.notReady, e.message);
      return;
    }
    if (!current()) return;
    phase(LookupPhase.updating);
    await _autoUpdate();
    if (!current()) return;

    final network = await _channel.network();
    final free = await _channel.freeSpace();
    final noTools = await _toolsMissing();
    if (!current()) return;
    state = state.copyWith(
      noTools: noTools,
      lookup: state.lookup.copyWith(network: network, freeBytes: free),
    );

    var attempt = const Attempt();
    final youtube = link.site.id == SiteId.youtube;
    while (current()) {
      if (attempt.updateFirst) {
        phase(LookupPhase.updating);
        await _updateQuietly();
      }
      if (attempt.wait > Duration.zero) await _wait(attempt.wait);
      if (!current()) return;
      phase(attempt.round == 0 ? LookupPhase.reading : LookupPhase.retrying);
      try {
        final out = await _channel.info(_newId('info'), infoArgs(link, wholeList: list, attempt: attempt));
        if (!current()) return;
        final info = MediaInfo.tryParse(out);
        if (info == null) throw const DownloaderError('failed', 'Unable to parse the video information');
        // The link was just read, so the phone is online: a "none" from before (Wi-Fi reconnecting) is old news.
        var now = network;
        if (now == Network.none) {
          now = await _channel.network();
          if (now == Network.none) now = Network.unknown;
          if (!current()) return;
          state = state.copyWith(lookup: state.lookup.copyWith(network: now));
        }
        _showInfo(info, now, free);
        return;
      } on DownloaderError catch (e) {
        if (!current()) return;
        var kind = classifyFailure(e.code, e.message);
        // Format / joining problems can't happen while only reading.
        if (const {
          FailureKind.subtitles,
          FailureKind.thumbnail,
          FailureKind.mergeFailed,
          FailureKind.formatMissing,
        }.contains(kind)) {
          kind = FailureKind.unknown;
        }
        final next = nextAttempt(attempt, kind, youtube: youtube, vimeo: link.site.id == SiteId.vimeo);
        if (next == null) {
          _lookupFailed(kind, e.message);
          return;
        }
        attempt = next;
      }
    }
  }

  void _showInfo(MediaInfo info, Network network, int free) {
    final link = state.lookup.link!;
    final base = state.lookup.choice;
    final advice = recommend(info, link.site, network: network, freeBytes: free, base: base);
    state = state.copyWith(
      lookup: state.lookup.copyWith(
        phase: LookupPhase.ready,
        info: () => info,
        advice: () => advice,
        // Recommended kind / size / list; the person's own settings stay.
        choice: base.copyWith(
          kind: advice.choice.kind,
          quality: advice.choice.quality,
          wholeList: info.isList,
          items: '',
          from: () => null,
          to: () => null,
        ),
      ),
    );
  }

  void _lookupFailed(FailureKind kind, String? message) {
    state = state.copyWith(
      lookup: state.lookup.copyWith(
        phase: LookupPhase.failed,
        failure: () => kind,
        detail: () => errorPart(message).trim().isEmpty ? null : errorPart(message).trim(),
      ),
    );
  }

  void setChoice(DownloadChoice choice) {
    state = state.copyWith(lookup: state.lookup.copyWith(choice: choice));
    _savePrefs(choice);
  }

  /// "This video only" ↔ "Whole list": reads the link again the other way.
  Future<void> setWholeList(bool whole) async {
    if (state.lookup.choice.wholeList == whole) return;
    state = state.copyWith(
      lookup: state.lookup.copyWith(choice: state.lookup.choice.copyWith(wholeList: whole)),
    );
    await lookup(wholeList: whole);
  }

  /// The command for the current choice (Advanced). Null when there is no link yet.
  String? previewCommand() {
    final l = state.lookup;
    final link = l.link;
    if (link == null) return null;
    final extra = checkExtraOptions(l.choice.extra);
    return commandPreview(downloadArgs(link, l.choice, extra: extra.args));
  }

  // ---- downloading -------------------------------------------------------------------------------------------------

  String _newId(String kind) => '$kind-${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  /// Puts the current link + choice in the download list (one download runs at a time).
  /// Returns false when the choice can't be downloaded (bad items, refused extra options, live).
  bool download() {
    final l = state.lookup;
    final link = l.link;
    final info = l.info;
    if (link == null || info == null) return false;
    if (itemsProblem(l.choice.items) != null || !checkExtraOptions(l.choice.extra).ok) return false;
    if (info.live == LiveState.live || info.live == LiveState.upcoming) return false;
    final list = info.isList || (link.hasList && l.choice.wholeList);
    // A phone without ffmpeg keeps the sound as the site gives it and downloads the whole video.
    final choice = state.noTools
        ? l.choice.copyWith(audioFormat: AudioFormat.original, from: () => null, to: () => null)
        : l.choice;
    final job = DownloadJob(
      id: _newId('dl'),
      url: link.url,
      link: link,
      title: info.title,
      siteName: link.site.name,
      summary: choice.summary,
      thumbnail: info.thumbnail,
      choice: choice,
      folder: list ? info.title : null,
      at: DateTime.now(),
      bytes: estimateBytes(info, choice),
    );
    state = state.copyWith(jobs: [job, ...state.jobs]);
    unawaited(_pump());
    return true;
  }

  /// Tries a finished / failed / stopped download again (from the beginning of what is missing).
  void retry(String id) {
    final old = _job(id);
    if (old == null || old.active) return;
    final link = old.link ?? readLink(old.url);
    if (link == null) return;
    final job = DownloadJob(
      id: _newId('dl'),
      url: old.url,
      link: link,
      title: old.title,
      siteName: old.siteName,
      summary: old.summary,
      thumbnail: old.thumbnail,
      choice: old.choice,
      folder: old.folder,
      at: DateTime.now(),
      bytes: old.bytes,
    );
    state = state.copyWith(
      jobs: [
        job,
        for (final j in state.jobs)
          if (j.id != id) j,
      ],
    );
    unawaited(_pump());
  }

  Future<void> cancel(String id) async {
    final job = _job(id);
    if (job == null || !job.active) return;
    if (job.status == JobStatus.queued) {
      _update(id, (j) => j.copyWith(status: JobStatus.cancelled, failure: () => FailureKind.cancelled));
      _saveHistory();
      return;
    }
    _cancelled.add(id);
    await _channel.cancel(id);
  }

  /// Removes a finished download from the list (the saved files stay on the phone).
  void remove(String id) {
    state = state.copyWith(
      jobs: [
        for (final j in state.jobs)
          if (j.id != id || j.active) j,
      ],
    );
    _saveHistory();
  }

  void clearFinished() {
    state = state.copyWith(
      jobs: [
        for (final j in state.jobs)
          if (j.active) j,
      ],
    );
    _saveHistory();
  }

  /// "Update now": gets the newest yt-dlp.
  Future<void> updateNow() async {
    state = state.copyWith(updating: true, updateResult: () => null);
    try {
      await _channel.prepare();
      final (updated, version) = await _channel.update();
      await _storage.setInt(StorageKey.downloaderUpdatedAt, DateTime.now().millisecondsSinceEpoch);
      state = state.copyWith(updating: false, version: () => version, updateResult: () => updated);
    } on Object {
      state = state.copyWith(updating: false, updateResult: () => null);
      rethrow;
    }
  }

  final Set<String> _cancelled = {};

  bool? _noTools;

  /// Asked once: ffmpeg in youtubedl-android has 4 KB-only parts, so a 16 KB-page phone downloads without it.
  Future<bool> _toolsMissing() async => _noTools ??= (await _channel.pageSize()) > 4096;

  DownloadJob? _job(String id) {
    for (final j in state.jobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  void _update(String id, DownloadJob Function(DownloadJob) change) {
    state = state.copyWith(jobs: [for (final j in state.jobs) j.id == id ? change(j) : j]);
  }

  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (true) {
        final next = state.jobs.reversed.where((j) => j.status == JobStatus.queued).firstOrNull;
        if (next == null) break;
        await _run(next);
      }
    } finally {
      _pumping = false;
    }
  }

  Future<void> _run(DownloadJob job) async {
    final link = job.link!;
    final work = ref.read(saveWorkProvider);
    final notifyTitle = job.title.length > 60 ? '${job.title.substring(0, 57)}…' : job.title;
    final youtube = link.site.id == SiteId.youtube;
    final list = job.folder != null;
    final workKey = workKeyOf('${link.url}|${job.summary}|${job.choice.items}|${job.choice.from}|${job.choice.to}');
    final extra = checkExtraOptions(job.choice.extra).args;
    var attempt = Attempt(noTools: await _toolsMissing());
    final saved = <SavedDownload>[];
    var lastPercent = -1;
    await work.start(notifyTitle, fetch: true);
    _update(job.id, (j) => j.copyWith(status: JobStatus.running));
    while (true) {
      if (_cancelled.remove(job.id)) {
        _finish(job.id, saved, JobStatus.cancelled, FailureKind.cancelled, null);
        await work.stop(notifyTitle, 'cancelled');
        return;
      }
      if (attempt.updateFirst) await _updateQuietly();
      if (attempt.wait > Duration.zero) {
        _update(job.id, (j) => j.copyWith(status: JobStatus.waiting, round: attempt.round));
        await _wait(attempt.wait);
        if (_cancelled.remove(job.id)) {
          _finish(job.id, saved, JobStatus.cancelled, FailureKind.cancelled, null);
          await work.stop(notifyTitle, 'cancelled');
          return;
        }
      }
      _update(job.id, (j) => j.copyWith(status: JobStatus.running, round: attempt.round));
      final sub = _channel.progress(job.id).listen((p) {
        _update(job.id, (j) {
          final items = p.items > 0 ? p.items : j.items;
          final item = p.item > 0 ? p.item : j.item;
          final part = p.progress ?? (p.savedCount != null ? 1.0 : (j.items > 0 ? 0.0 : j.progress));
          final overall = items > 0 ? ((item - 1).clamp(0, items) + part) / items : part;
          final percent = (overall * 100).floor().clamp(0, 100);
          if (percent != lastPercent) {
            lastPercent = percent;
            unawaited(work.progress(notifyTitle, percent));
          }
          return j.copyWith(
            progress: overall.clamp(0.0, 1.0),
            item: item,
            items: items,
            speed: () => p.speed ?? j.speed,
            eta: () => p.eta ?? j.eta,
          );
        });
      });
      try {
        final files = await _channel.download(
          jobId: job.id,
          args: downloadArgs(link, job.choice, attempt: attempt, extra: extra),
          workKey: workKey,
          audio: job.choice.kind == SaveKind.audio,
          folder: job.folder,
          archive: list,
        );
        // Not awaited: closing a listener can wait on the event stream (GOTCHAS).
        unawaited(sub.cancel());
        _addNew(saved, files);
        _cancelled.remove(job.id);
        _finish(job.id, saved, JobStatus.done, null, null);
        await work.stop(notifyTitle, 'saved');
        return;
      } on DownloaderError catch (e) {
        // Not awaited: closing a listener can wait on the event stream (GOTCHAS).
        unawaited(sub.cancel());
        _addNew(saved, e.files);
        final kind = _cancelled.remove(job.id) ? FailureKind.cancelled : classifyFailure(e.code, e.message);
        // A list that saved some items and then hit a final problem is "partly" done.
        final next = list && saved.isNotEmpty && kind == FailureKind.unknown
            ? null
            : nextAttempt(attempt, kind, youtube: youtube, vimeo: link.site.id == SiteId.vimeo);
        if (next == null) {
          final status = kind == FailureKind.cancelled
              ? JobStatus.cancelled
              : (saved.isNotEmpty ? JobStatus.partly : JobStatus.failed);
          _finish(job.id, saved, status, kind, errorPart(e.message).trim());
          await work.stop(
            notifyTitle,
            status == JobStatus.cancelled ? 'cancelled' : (saved.isEmpty ? 'failed' : 'saved'),
          );
          return;
        }
        attempt = next;
        _update(job.id, (j) => j.copyWith(saved: List.of(saved), failure: () => kind));
      }
    }
  }

  void _addNew(List<SavedDownload> saved, List<SavedDownload> files) {
    for (final f in files) {
      if (!saved.any((s) => s.uri == f.uri)) saved.add(f);
    }
  }

  void _finish(String id, List<SavedDownload> saved, JobStatus status, FailureKind? failure, String? detail) {
    _update(
      id,
      (j) => j.copyWith(
        status: status,
        saved: List.of(saved),
        failure: () => failure,
        detail: () => detail == null || detail.isEmpty ? null : detail,
        progress: status == JobStatus.done ? 1 : j.progress,
        speed: () => null,
        eta: () => null,
      ),
    );
    _saveHistory();
  }
}

final downloaderProvider = NotifierProvider<DownloaderController, DownloaderState>(DownloaderController.new);
