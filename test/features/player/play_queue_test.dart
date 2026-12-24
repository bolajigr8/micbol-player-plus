import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:micbol_player/features/player/data/play_queue.dart';

QueueItem q(String name) => QueueItem(uri: 'content://$name', title: name);

List<String> titles(PlayQueue queue) => [for (final i in queue.items) i.title];

void main() {
  final abcd = [q('a'), q('b'), q('c'), q('d')];

  test('starts at the tapped song; next / previous / end', () {
    var queue = PlayQueue.start(abcd, 2);
    expect(queue.current.title, 'c');
    expect(queue.autoNextPos, 3);
    queue = queue.moveTo(3);
    expect(queue.autoNextPos, isNull, reason: 'repeat off: stop after the last song');
    expect(queue.skipNextPos, isNull);
    expect(queue.skipPreviousPos, 2);
    expect(queue.moveTo(0).skipPreviousPos, 0, reason: 'first song: previous restarts it');
  });

  test('repeat all wraps around; repeat one prepares nothing (the file loops)', () {
    final all = PlayQueue.start(abcd, 3, repeat: PlayRepeat.all);
    expect(all.autoNextPos, 0);
    expect(all.skipNextPos, 0);
    expect(all.moveTo(0).skipPreviousPos, 3);
    expect(all.preloadItem!.title, 'a');

    final one = PlayQueue.start(abcd, 1, repeat: PlayRepeat.one);
    expect(one.preloadItem, isNull);
    expect(one.skipNextPos, 2, reason: 'the next button still moves on');
    expect(one.moveTo(3).skipNextPos, 0);
  });

  test('shuffle keeps the current song first and has every song once; off restores the order', () {
    final queue = PlayQueue.start(abcd, 2, shuffle: true, random: Random(1));
    expect(queue.pos, 0);
    expect(queue.current.title, 'c');
    expect(titles(queue)..sort(), ['a', 'b', 'c', 'd']);

    final moved = queue.moveTo(2);
    final playing = moved.current.title;
    final unshuffled = moved.withShuffle(false);
    expect(titles(unshuffled), ['a', 'b', 'c', 'd']);
    expect(unshuffled.current.title, playing, reason: 'the song playing keeps playing');
  });

  test('play next goes right after the current song, add to queue at the end; ids stay unique', () {
    var queue = PlayQueue.start(abcd, 1).insertNext([q('x')]);
    expect(titles(queue), ['a', 'b', 'x', 'c', 'd']);
    expect(queue.autoNextPos, 2);
    queue = queue.append([q('b')]);
    expect(titles(queue), ['a', 'b', 'x', 'c', 'd', 'b']);
    expect(queue.entries.map((e) => e.id).toSet().length, 6, reason: 'the same song twice is two places');
    expect(titles(queue.withShuffle(true, random: Random(3)).withShuffle(false)), ['a', 'b', 'x', 'c', 'd', 'b']);
  });

  test('remove before, at and after the current song', () {
    final queue = PlayQueue.start(abcd, 2);
    final before = queue.removeAt(0)!;
    expect(before.current.title, 'c');
    expect(before.pos, 1);

    final current = queue.removeAt(2)!;
    expect(current.current.title, 'd', reason: 'the following song takes its place');

    final last = PlayQueue.start(abcd, 3).removeAt(3)!;
    expect(last.current.title, 'c');

    expect(PlayQueue.start([q('a')], 0).removeAt(0), isNull, reason: 'empty queue');
  });

  test('move keeps the playing song current', () {
    final queue = PlayQueue.start(abcd, 1).move(3, 0);
    expect(titles(queue), ['d', 'a', 'b', 'c']);
    expect(queue.current.title, 'b');
    expect(queue.pos, 2);
    expect(titles(queue.withShuffle(true, random: Random(2)).withShuffle(false)), ['d', 'a', 'b', 'c']);
  });

  test('an empty list cannot start a queue; a too-big index is clamped', () {
    expect(() => PlayQueue.start(const [], 0), throwsArgumentError);
    expect(PlayQueue.start(abcd, 99).current.title, 'd');
  });
}
