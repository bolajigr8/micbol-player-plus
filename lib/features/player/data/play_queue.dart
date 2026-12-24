/// What plays, in which order: shuffle, repeat, next/previous, play next, add, remove, move. Pure Dart, immutable.
library;

import 'dart:math';

import '../../../core/media/queue_item.dart';

enum PlayRepeat { off, all, one }

/// One place in the queue. [id] tells apart the same song added twice.
class QueueEntry {
  const QueueEntry(this.id, this.item);

  final int id;
  final QueueItem item;

  @override
  String toString() => 'QueueEntry($id, ${item.title})';
}

class PlayQueue {
  const PlayQueue._({
    required this.entries,
    required this.originalIds,
    required this.pos,
    required this.shuffle,
    required this.repeat,
    required this.nextId,
  });

  /// A new queue that starts at [startIndex] of [items]. With [shuffle] the tapped song plays first.
  factory PlayQueue.start(
    List<QueueItem> items,
    int startIndex, {
    bool shuffle = false,
    PlayRepeat repeat = PlayRepeat.off,
    Random? random,
  }) {
    if (items.isEmpty) throw ArgumentError('A queue needs at least one item');
    final start = startIndex.clamp(0, items.length - 1);
    final entries = [for (var i = 0; i < items.length; i++) QueueEntry(i, items[i])];
    final base = PlayQueue._(
      entries: entries,
      originalIds: [for (final e in entries) e.id],
      pos: start,
      shuffle: false,
      repeat: repeat,
      nextId: items.length,
    );
    return shuffle ? base.withShuffle(true, random: random) : base;
  }

  /// Play order.
  final List<QueueEntry> entries;

  /// Order before shuffling (ids), to go back when shuffle is turned off.
  final List<int> originalIds;

  /// Index in [entries] of what is playing.
  final int pos;
  final bool shuffle;
  final PlayRepeat repeat;
  final int nextId;

  int get length => entries.length;
  QueueEntry get currentEntry => entries[pos];
  QueueItem get current => entries[pos].item;
  List<QueueItem> get items => [for (final e in entries) e.item];

  PlayQueue _copy({
    List<QueueEntry>? entries,
    List<int>? originalIds,
    int? pos,
    bool? shuffle,
    PlayRepeat? repeat,
    int? nextId,
  }) => PlayQueue._(
    entries: entries ?? this.entries,
    originalIds: originalIds ?? this.originalIds,
    pos: pos ?? this.pos,
    shuffle: shuffle ?? this.shuffle,
    repeat: repeat ?? this.repeat,
    nextId: nextId ?? this.nextId,
  );

  /// What follows by itself when the current song ends (null = stop). Repeat-one is handled by the player itself
  /// (the same file loops), so here it behaves like "off" for the following song.
  int? get autoNextPos {
    if (pos + 1 < length) return pos + 1;
    return repeat == PlayRepeat.all ? 0 : null;
  }

  /// The "next" button: always moves on; wraps around unless repeat is off.
  int? get skipNextPos {
    if (pos + 1 < length) return pos + 1;
    return repeat == PlayRepeat.off ? null : 0;
  }

  /// The "previous" button (after the player decided not to just restart the song).
  int get skipPreviousPos {
    if (pos > 0) return pos - 1;
    return repeat == PlayRepeat.all ? length - 1 : 0;
  }

  /// The song to get ready for gapless playback, or null.
  QueueItem? get preloadItem {
    if (repeat == PlayRepeat.one) return null;
    final next = autoNextPos;
    return next == null ? null : entries[next].item;
  }

  PlayQueue moveTo(int newPos) => _copy(pos: newPos.clamp(0, length - 1));

  PlayQueue withRepeat(PlayRepeat mode) => _copy(repeat: mode);

  /// Shuffle on: the current song stays first and the rest are mixed. Off: back to the original order.
  PlayQueue withShuffle(bool on, {Random? random}) {
    final current = currentEntry;
    if (on) {
      final rest = [
        for (final e in entries)
          if (e.id != current.id) e,
      ]..shuffle(random ?? Random());
      return _copy(entries: [current, ...rest], pos: 0, shuffle: true);
    }
    final byId = {for (final e in entries) e.id: e};
    final ordered = [
      for (final id in originalIds)
        if (byId.containsKey(id)) byId[id]!,
    ];
    return _copy(entries: ordered, pos: ordered.indexWhere((e) => e.id == current.id), shuffle: false);
  }

  /// "Play next": right after the current song.
  PlayQueue insertNext(List<QueueItem> items) {
    final added = [for (var i = 0; i < items.length; i++) QueueEntry(nextId + i, items[i])];
    final currentId = currentEntry.id;
    final at = originalIds.indexOf(currentId) + 1;
    return _copy(
      entries: [...entries.sublist(0, pos + 1), ...added, ...entries.sublist(pos + 1)],
      originalIds: [...originalIds.sublist(0, at), for (final e in added) e.id, ...originalIds.sublist(at)],
      nextId: nextId + items.length,
    );
  }

  /// "Add to queue": at the end.
  PlayQueue append(List<QueueItem> items) {
    final added = [for (var i = 0; i < items.length; i++) QueueEntry(nextId + i, items[i])];
    return _copy(
      entries: [...entries, ...added],
      originalIds: [...originalIds, for (final e in added) e.id],
      nextId: nextId + items.length,
    );
  }

  /// Removes one place. Returns null when the queue would be empty. When the current song is removed, the song
  /// that took its place becomes current (the caller starts playing it).
  PlayQueue? removeAt(int index) {
    if (length <= 1) return null;
    final removed = entries[index];
    final list = [...entries]..removeAt(index);
    var newPos = pos;
    if (index < pos) newPos = pos - 1;
    if (newPos >= list.length) newPos = repeat == PlayRepeat.all ? 0 : list.length - 1;
    return _copy(entries: list, originalIds: [...originalIds]..remove(removed.id), pos: newPos);
  }

  /// Drag to reorder. The playing song keeps playing.
  PlayQueue move(int from, int to) {
    if (from == to) return this;
    final currentId = currentEntry.id;
    final list = [...entries];
    final moved = list.removeAt(from);
    list.insert(to.clamp(0, list.length), moved);
    final ids = shuffle ? originalIds : [for (final e in list) e.id];
    return _copy(entries: list, originalIds: ids, pos: list.indexWhere((e) => e.id == currentId));
  }
}
