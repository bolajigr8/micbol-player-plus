import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The voice files for Notes to audio (D-37): Kokoro v1.0 (Apache-2.0), the same voices as the Elder videos, in the
/// small "int8" form made for phones by the sherpa-onnx project. Downloaded once (about 148 MB), then fully offline.
abstract final class VoicePack {
  static const id = 'kokoro-int8-multi-lang-v1_0';

  /// A fixed version of the files, so a later change on the site can't break the app.
  static const _revision = '57adb37fc0e8d4bd430cfc1b8f8c2294945b9af2';
  static const _base = 'https://huggingface.co/csukuangfj/kokoro-int8-multi-lang-v1_0/resolve/$_revision';

  static const model = 'model.int8.onnx';
  static const voices = 'voices.bin';
  static const tokens = 'tokens.txt';
  static const lexicon = 'lexicon-us-en.txt';
  static const licence = 'LICENSE';

  /// Each file with its exact size (a file of another size is downloaded again).
  static const files = <(String, int)>[
    (tokens, 687),
    (licence, 11358),
    (lexicon, 5956885),
    (voices, 28200960),
    (model, 114202993),
  ];

  static int get totalBytes => files.fold(0, (n, f) => n + f.$2);

  static Uri url(String name) => Uri.parse('$_base/$name');
}

/// A voice the person can choose. [speaker] = its number in voices.bin.
class NotesVoice {
  const NotesVoice(this.id, this.name, this.speaker, this.about);

  final String id;
  final String name;
  final int speaker;
  final String about;
}

/// English voices of Kokoro v1.0. Michael (the Elder videos' voice) comes first and is the default.
const notesVoices = [
  NotesVoice('am_michael', 'Michael', 16, 'Calm man · like the Elder videos'),
  NotesVoice('bm_george', 'George', 26, 'Man · British'),
  NotesVoice('am_adam', 'Adam', 11, 'Man · deep'),
  NotesVoice('af_heart', 'Heart', 3, 'Woman · warm'),
  NotesVoice('bf_emma', 'Emma', 21, 'Woman · British'),
  NotesVoice('af_bella', 'Bella', 2, 'Woman · bright'),
];

NotesVoice voiceById(String? id) => notesVoices.firstWhere((v) => v.id == id, orElse: () => notesVoices.first);

/// How a download went.
sealed class VoiceDownloadEvent {
  const VoiceDownloadEvent();
}

final class VoiceDownloadProgress extends VoiceDownloadEvent {
  const VoiceDownloadProgress(this.received, this.total);

  final int received;
  final int total;
}

final class VoiceDownloadDone extends VoiceDownloadEvent {
  const VoiceDownloadDone();
}

/// [code]: "offline" (no internet), "storage_full", "cancelled", "server" or "failed".
final class VoiceDownloadFailed extends VoiceDownloadEvent {
  const VoiceDownloadFailed(this.code);

  final String code;
}

/// Where the voice files live, and getting them.
abstract interface class VoiceFiles {
  /// The folder with the voice files (in the app's own storage; removed with the app).
  Future<String> folder();

  /// All files are there with the right sizes.
  Future<bool> isReady();

  /// Downloads what is missing; a broken download goes on where it stopped.
  Stream<VoiceDownloadEvent> download();

  void cancel();

  /// Frees the space (the voice can be downloaded again later).
  Future<void> remove();
}

/// The real files, downloaded over HTTPS with Android's network (no extra package).
class VoiceFilesOnPhone implements VoiceFiles {
  VoiceFilesOnPhone(this._root, {this.retries = 6, this.retryWait = const Duration(seconds: 2)});

  /// Returns the app's private support folder (path_provider).
  final Future<String> Function() _root;

  /// Tries per file on a broken connection; the waits between them double (2, 4, 8 … s).
  final int retries;
  final Duration retryWait;

  HttpClient? _client;
  bool _cancelled = false;

  @override
  Future<String> folder() async => p.join(await _root(), 'voices', VoicePack.id);

  @override
  Future<bool> isReady() async {
    final dir = await folder();
    for (final (name, size) in VoicePack.files) {
      final f = File(p.join(dir, name));
      if (!f.existsSync() || f.lengthSync() != size) return false;
    }
    return true;
  }

  @override
  Stream<VoiceDownloadEvent> download() async* {
    _cancelled = false;
    final dir = await folder();
    await Directory(dir).create(recursive: true);
    final client = _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 20);
    final total = VoicePack.totalBytes;
    var done = 0;
    try {
      for (final (name, size) in VoicePack.files) {
        final file = File(p.join(dir, name));
        if (file.existsSync() && file.lengthSync() == size) {
          done += size;
          yield VoiceDownloadProgress(done, total);
          continue;
        }
        final part = File('${file.path}.part');
        // A weak connection often breaks: try again by itself (goes on where it stopped) before telling the person.
        for (var attempt = 1; ; attempt++) {
          try {
            await for (final have in _fetch(client, name, size, part)) {
              yield VoiceDownloadProgress(done + have, total);
            }
            break;
          } on Object catch (e) {
            final network = e is SocketException || e is TimeoutException || e is HttpException || e is _CutShort;
            if (_cancelled || !network || attempt >= retries) rethrow;
            await Future<void>.delayed(retryWait * (1 << (attempt - 1)));
            if (_cancelled) rethrow;
          }
        }
        if (_cancelled) {
          yield const VoiceDownloadFailed('cancelled');
          return;
        }
        await part.rename(file.path);
        done += size;
        yield VoiceDownloadProgress(done, total);
      }
      yield const VoiceDownloadDone();
    } on _ServerSaidNo {
      yield const VoiceDownloadFailed('server');
    } on _CutShort {
      yield VoiceDownloadFailed(_cancelled ? 'cancelled' : 'offline');
    } on SocketException {
      yield VoiceDownloadFailed(_cancelled ? 'cancelled' : 'offline');
    } on TimeoutException {
      yield VoiceDownloadFailed(_cancelled ? 'cancelled' : 'offline');
    } on HttpException {
      yield VoiceDownloadFailed(_cancelled ? 'cancelled' : 'offline');
    } on FileSystemException catch (e) {
      // ENOSPC = 28: no space left on the phone.
      yield VoiceDownloadFailed(e.osError?.errorCode == 28 ? 'storage_full' : 'failed');
    } finally {
      client.close(force: true);
      _client = null;
    }
  }

  /// Downloads one file into [part], continuing after what is already there; yields how much of it is there.
  Stream<int> _fetch(HttpClient client, String name, int size, File part) async* {
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > size) {
      part.deleteSync();
      have = 0;
    }
    if (have == size) return;
    final request = await client.getUrl(VoicePack.url(name));
    if (have > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
    final response = await request.close();
    if (response.statusCode == HttpStatus.ok) {
      have = 0; // the server sent the whole file
    } else if (response.statusCode != HttpStatus.partialContent) {
      await response.drain<void>();
      throw const _ServerSaidNo();
    }
    final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var lastShown = DateTime.now();
    try {
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        if (_cancelled) return;
        sink.add(chunk);
        have += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastShown) > const Duration(milliseconds: 300)) {
          lastShown = now;
          yield have;
        }
      }
    } finally {
      await sink.close();
    }
    if (_cancelled) return;
    if (have != size) throw const _CutShort();
    yield have;
  }

  @override
  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }

  @override
  Future<void> remove() async {
    final dir = Directory(await folder());
    if (dir.existsSync()) await dir.delete(recursive: true);
  }
}

/// The connection ended before the whole file came (counts as a broken connection).
class _CutShort implements Exception {
  const _CutShort();
}

/// The file server answered with an error (not a broken connection).
class _ServerSaidNo implements Exception {
  const _ServerSaidNo();
}
