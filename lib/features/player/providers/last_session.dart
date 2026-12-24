import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/media/queue_item.dart';
import '../../../core/services/storage_service.dart';

/// What was playing last, and where: shown as "Continue where you stopped" when nothing is open.
@immutable
class LastSession {
  const LastSession({
    required this.items,
    required this.index,
    required this.position,
    required this.length,
    required this.video,
  });

  final List<QueueItem> items;
  final int index;
  final Duration position;
  final Duration length;

  /// It was open in the video player (a video played as audio opens in the music player again).
  final bool video;

  QueueItem get current => items[index];

  double? get fraction =>
      length <= Duration.zero ? null : (position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);

  /// A little earlier, so the person hears where they were.
  Duration get startAt => position > const Duration(seconds: 2) ? position - const Duration(seconds: 2) : Duration.zero;
}

/// Remembers the playing list and the place in it, so closing the app (or the phone closing it) loses nothing.
/// The list is written when it changes, the place every few seconds (a tiny text).
class LastSessionStore extends Notifier<LastSession?> {
  /// Songs kept on each side of the current one; more would make the saved text big.
  static const int keepAround = 100;

  StorageService get _storage => ref.read(storageServiceProvider);

  // What is being recorded now (the state only changes when playing stops: nobody looks at it before).
  List<QueueItem> _items = const [];
  bool _video = false;

  @override
  LastSession? build() => _read();

  /// The item at [index] of [items] started.
  void opened(List<QueueItem> items, int index, {required bool video}) {
    if (index < 0 || index >= items.length) return;
    final from = (index - keepAround).clamp(0, items.length);
    final to = (index + keepAround).clamp(0, items.length);
    final kept = items.sublist(from, to);
    final same = video == _video && listEquals(kept, _items);
    _items = kept;
    _video = video;
    if (!same) {
      final text = jsonEncode({
        'video': video,
        'items': [for (final i in kept) _toMap(i)],
      });
      unawaited(_storage.setString(StorageKey.lastSession, text));
    }
    place(items[index], Duration.zero, items[index].duration ?? Duration.zero);
  }

  /// [item] is at [position] now.
  void place(QueueItem item, Duration position, Duration length) {
    final index = _items.indexOf(item);
    if (index < 0) return;
    final text = '$index|${position.inMilliseconds}|${length.inMilliseconds}';
    unawaited(_storage.setString(StorageKey.lastPlace, text));
  }

  /// Playing stopped: show what can be continued.
  void refresh() => state = _read();

  /// Finished, or the person closed it: nothing to continue.
  void clear() {
    _items = const [];
    unawaited(_storage.remove(StorageKey.lastSession));
    unawaited(_storage.remove(StorageKey.lastPlace));
    state = null;
  }

  /// [uri] was deleted from the phone.
  void forget(String uri) {
    final saved = _read();
    if (saved != null && saved.items.any((i) => i.uri == uri)) clear();
  }

  LastSession? _read() {
    try {
      final text = _storage.getString(StorageKey.lastSession);
      final place = _storage.getString(StorageKey.lastPlace)?.split('|').map(int.parse).toList();
      if (text == null || place == null || place.length != 3) return null;
      final map = jsonDecode(text) as Map<String, Object?>;
      final items = [for (final m in map['items']! as List<Object?>) _fromMap(m! as Map<String, Object?>)];
      if (place[0] < 0 || place[0] >= items.length) return null;
      return LastSession(
        items: items,
        index: place[0],
        position: Duration(milliseconds: place[1]),
        length: Duration(milliseconds: place[2]),
        video: map['video'] == true,
      );
    } on Object {
      return null; // unreadable (an older version): nothing to continue
    }
  }

  static Map<String, Object?> _toMap(QueueItem i) => {
    'u': i.uri,
    't': i.title,
    'a': ?i.artist,
    'l': ?i.album,
    'd': ?i.durationMs,
    if (i.isVideo) 'v': true,
  };

  static QueueItem _fromMap(Map<String, Object?> m) => QueueItem(
    uri: m['u']! as String,
    title: m['t']! as String,
    artist: m['a'] as String?,
    album: m['l'] as String?,
    durationMs: m['d'] as int?,
    isVideo: m['v'] == true,
  );
}

final lastSessionProvider = NotifierProvider<LastSessionStore, LastSession?>(LastSessionStore.new);
