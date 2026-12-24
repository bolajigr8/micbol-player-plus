import 'package:flutter/services.dart';

import '../../../core/platform/media_job.dart';
import '../logic/advice.dart';

/// One file the downloader saved (Movies or Music › MICBOL Player › Downloads).
class SavedDownload {
  const SavedDownload({required this.uri, required this.name, required this.isAudio, this.size = 0});

  factory SavedDownload.fromMap(Map<Object?, Object?> m) => SavedDownload(
    uri: '${m['uri'] ?? ''}',
    name: '${m['name'] ?? ''}',
    isAudio: m['kind'] == 'audio',
    size: (m['size'] as num?)?.toInt() ?? 0,
  );

  final String uri;
  final String name;
  final bool isAudio;
  final int size;

  Map<String, Object?> toJson() => {'uri': uri, 'name': name, 'kind': isAudio ? 'audio' : 'video', 'size': size};
}

/// A failed downloader call. [files]: what was already saved (a list that stopped half-way).
class DownloaderError implements Exception {
  const DownloaderError(this.code, this.message, {this.files = const []});

  factory DownloaderError.from(PlatformException e) {
    final details = e.details;
    final raw = details is Map ? details['files'] : null;
    return DownloaderError(
      e.code,
      e.message,
      files: [
        if (raw is List)
          for (final f in raw)
            if (f is Map) SavedDownload.fromMap(f),
      ],
    );
  }

  final String code;
  final String? message;
  final List<SavedDownload> files;

  @override
  String toString() => 'DownloaderError($code)';
}

/// Progress of one download: [progress] 0..1 of the current file, item [item] of [items] in a list.
class DownloadProgress {
  const DownloadProgress({this.progress, this.item = 0, this.items = 0, this.eta, this.speed, this.savedCount});

  factory DownloadProgress.fromEvent(JobEvent e) => DownloadProgress(
    progress: e.progress,
    item: (e.data['item'] as num?)?.toInt() ?? 0,
    items: (e.data['items'] as num?)?.toInt() ?? 0,
    eta: (e.data['eta'] as num?)?.toInt(),
    speed: e.data['speed'] as String?,
    savedCount: e.data['file'] == null ? null : (e.data['count'] as num?)?.toInt(),
  );

  final double? progress;
  final int item;
  final int items;

  /// Seconds left of this file (yt-dlp's guess).
  final int? eta;

  /// "1.2MiB/s".
  final String? speed;

  /// Set when a file was just saved: how many so far.
  final int? savedCount;
}

/// Dart side of Downloader.kt (MICBOL Player Plus only). Tests use a fake.
abstract class DownloaderChannel {
  /// Gets yt-dlp ready (unpacks it the first time). Returns its version.
  Future<String?> prepare();

  /// Gets the newest yt-dlp. Returns (updated?, version).
  Future<(bool, String?)> update({bool nightly = false});

  /// Runs yt-dlp with -J; returns its JSON output.
  Future<String> info(String jobId, List<String> args);

  Future<List<SavedDownload>> download({
    required String jobId,
    required List<String> args,
    required String workKey,
    required bool audio,
    String? folder,
    bool archive = false,
  });

  Stream<DownloadProgress> progress(String jobId);

  Future<void> cancel(String jobId);

  Future<Network> network();

  Future<int> freeSpace();

  /// The phone's memory page size in bytes (4096 on most phones; 16384 on some new ones, where ffmpeg can't run).
  Future<int> pageSize();

  /// Forgets a stopped download (its pieces and list archive): the next try starts from the beginning.
  Future<void> forget(String workKey);

  /// Text other apps share to the app ("Share → MICBOL Player Plus").
  Stream<String> get sharedTexts;
}

class NativeDownloaderChannel implements DownloaderChannel {
  NativeDownloaderChannel(this._jobs);

  static const MethodChannel _channel = MethodChannel('${NativeChannels.prefix}/downloader');
  static const EventChannel _links = EventChannel('${NativeChannels.prefix}/shared_links');

  final JobStreams _jobs;

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw DownloaderError.from(e);
    } on MissingPluginException {
      throw const DownloaderError('not_ready', 'The downloader is not in this app');
    }
  }

  @override
  Future<String?> prepare() async {
    final m = await _call<Map<Object?, Object?>>('prepare');
    return m?['version'] as String?;
  }

  @override
  Future<(bool, String?)> update({bool nightly = false}) async {
    final m = await _call<Map<Object?, Object?>>('update', {'channel': nightly ? 'nightly' : 'stable'});
    return (m?['status'] == 'done', m?['version'] as String?);
  }

  @override
  Future<String> info(String jobId, List<String> args) async {
    final m = await _call<Map<Object?, Object?>>('info', {'jobId': jobId, 'args': args});
    return '${m?['out'] ?? ''}';
  }

  @override
  Future<List<SavedDownload>> download({
    required String jobId,
    required List<String> args,
    required String workKey,
    required bool audio,
    String? folder,
    bool archive = false,
  }) async {
    final m = await _call<Map<Object?, Object?>>('download', {
      'jobId': jobId,
      'args': args,
      'workKey': workKey,
      'saveAs': audio ? 'audio' : 'video',
      'folder': folder,
      'archive': archive,
    });
    final files = m?['files'];
    return [
      if (files is List)
        for (final f in files)
          if (f is Map) SavedDownload.fromMap(f),
    ];
  }

  @override
  Stream<DownloadProgress> progress(String jobId) => _jobs.eventsOf(jobId).map(DownloadProgress.fromEvent);

  @override
  Future<void> cancel(String jobId) async {
    try {
      await _call<bool>('cancel', {'jobId': jobId});
    } on DownloaderError {
      // already finished
    }
  }

  @override
  Future<int> pageSize() async {
    try {
      return (await _call<num>('pageSize'))?.toInt() ?? 4096;
    } on DownloaderError {
      return 4096;
    }
  }

  @override
  Future<Network> network() async {
    try {
      return switch (await _call<String>('network')) {
        'wifi' => Network.wifi,
        'mobile' => Network.mobile,
        'none' => Network.none,
        _ => Network.unknown,
      };
    } on DownloaderError {
      return Network.unknown;
    }
  }

  @override
  Future<int> freeSpace() async {
    try {
      return (await _call<num>('freeSpace'))?.toInt() ?? 1 << 40;
    } on DownloaderError {
      return 1 << 40;
    }
  }

  @override
  Future<void> forget(String workKey) async {
    try {
      await _call<void>('forget', {'workKey': workKey});
    } on DownloaderError {
      // nothing to forget
    }
  }

  @override
  Stream<String> get sharedTexts =>
      _links.receiveBroadcastStream().map((e) => '${(e as Map<Object?, Object?>)['text'] ?? ''}');
}
