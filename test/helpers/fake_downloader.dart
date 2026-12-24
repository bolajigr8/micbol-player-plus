import 'dart:async';
import 'dart:convert';

import 'package:micbol_player/features/downloader/data/downloader_channel.dart';
import 'package:micbol_player/features/downloader/logic/advice.dart';

/// A pretend Downloader.kt. Answers are queued: a String (JSON) / list of files, or a [DownloaderError].
class FakeDownloaderChannel implements DownloaderChannel {
  final infoAnswers = <Object>[];
  final downloadAnswers = <Object>[];

  /// Args of every info / download call.
  final infoCalls = <List<String>>[];
  final downloadCalls = <List<String>>[];
  final downloadFolders = <String?>[];
  final cancelled = <String>[];
  int updates = 0;
  int prepares = 0;
  Network net = Network.wifi;
  int free = 20 * 1024 * 1024 * 1024;
  String version = '2026.12.12';

  /// When set, a download waits for this before answering (to see progress / stop it).
  Completer<void>? holdDownload;
  final _progress = StreamController<(String, DownloadProgress)>.broadcast();
  final _shared = StreamController<String>.broadcast();
  String? lastJobId;

  void emit(DownloadProgress p) => _progress.add((lastJobId!, p));
  void share(String text) => _shared.add(text);

  @override
  Future<String?> prepare() async {
    prepares++;
    return version;
  }

  @override
  Future<(bool, String?)> update({bool nightly = false}) async {
    updates++;
    if (updateAnswers.isNotEmpty) {
      final answer = updateAnswers.removeAt(0);
      if (answer is DownloaderError) throw answer;
    }
    return (true, version);
  }

  /// Answers for the next update calls: a [DownloaderError] fails it; anything else = updated.
  final updateAnswers = <Object>[];

  @override
  Future<String> info(String jobId, List<String> args) async {
    infoCalls.add(args);
    final a = infoAnswers.isEmpty
        ? const DownloaderError('failed', 'ERROR: no answer queued')
        : infoAnswers.removeAt(0);
    if (a is DownloaderError) throw a;
    return a is String ? a : jsonEncode(a);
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
    lastJobId = jobId;
    downloadCalls.add(args);
    downloadFolders.add(folder);
    final hold = holdDownload;
    if (hold != null) {
      await hold.future;
      if (cancelled.contains(jobId)) throw const DownloaderError('cancelled', null);
    }
    final a = downloadAnswers.isEmpty
        ? [
            SavedDownload(
              uri: 'content://media/external/video/media/9',
              name: 'Video [abc].mp4',
              isAudio: audio,
              size: 9,
            ),
          ]
        : downloadAnswers.removeAt(0);
    if (a is DownloaderError) throw a;
    return a as List<SavedDownload>;
  }

  @override
  Stream<DownloadProgress> progress(String jobId) => _progress.stream.where((e) => e.$1 == jobId).map((e) => e.$2);

  @override
  Future<void> cancel(String jobId) async {
    cancelled.add(jobId);
    final hold = holdDownload;
    if (hold != null && !hold.isCompleted) hold.complete();
  }

  @override
  Future<Network> network() async => net;

  @override
  Future<int> freeSpace() async => free;

  /// 16384 = a phone where ffmpeg can't run.
  int page = 4096;

  @override
  Future<int> pageSize() async => page;

  @override
  Future<void> forget(String workKey) async {}

  @override
  Stream<String> get sharedTexts => _shared.stream;
}

/// A YouTube-like 10-minute video (1080/720/480/360).
Map<String, Object?> fakeVideo({double duration = 600, String title = 'Sunday service', String live = 'not_live'}) => {
  'id': 'abc123def45',
  'title': title,
  'uploader': 'Grace Church',
  'duration': duration,
  'live_status': live,
  'formats': [
    {'format_id': '140', 'ext': 'm4a', 'vcodec': 'none', 'acodec': 'mp4a.40.2', 'abr': 129.5, 'filesize': 9700000},
    {'format_id': '137', 'ext': 'mp4', 'height': 1080, 'vcodec': 'avc1', 'acodec': 'none', 'filesize': 150000000},
    {'format_id': '136', 'ext': 'mp4', 'height': 720, 'vcodec': 'avc1', 'acodec': 'none', 'filesize': 80000000},
    {'format_id': '135', 'ext': 'mp4', 'height': 480, 'vcodec': 'avc1', 'acodec': 'none', 'filesize': 40000000},
    {'format_id': '18', 'ext': 'mp4', 'height': 360, 'vcodec': 'avc1', 'acodec': 'mp4a', 'tbr': 600},
  ],
};

Map<String, Object?> fakeList(int n) => {
  '_type': 'playlist',
  'id': 'PL1',
  'title': 'Faith series',
  'playlist_count': n,
  'entries': [
    for (var i = 0; i < n; i++) {'id': 'v$i', 'title': 'Part ${i + 1}', 'duration': 600},
  ],
};
