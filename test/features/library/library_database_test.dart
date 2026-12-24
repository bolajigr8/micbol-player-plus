import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/media/media_entry.dart';

import '../../helpers/fake_library.dart';

void main() {
  test('replaceKind stores a fresh list per kind and watchers see it', () async {
    final db = testDatabase();
    addTearDown(db.close);

    final song = MediaEntry.fromMap(row(1, 'Song', artist: 'Ade', album: 'Live', albumId: 4), MediaKind.audio);
    final clip = MediaEntry.fromMap(row(1, 'Clip', kind: 'video'), MediaKind.video);

    final seen = <List<MediaEntry>>[];
    final sub = db.watchKind(MediaKind.audio).listen(seen.add);
    addTearDown(sub.cancel);

    await db.replaceKind(MediaKind.audio, [song]);
    await db.replaceKind(MediaKind.video, [clip]);

    // Same id, different kind → both kept.
    expect(await db.allOfKind(MediaKind.audio), [song]);
    expect(await db.allOfKind(MediaKind.video), [clip]);

    final stored = (await db.allOfKind(MediaKind.audio)).single;
    expect(stored.artist, 'Ade');
    expect(stored.albumId, 4);
    expect(stored.durationMs, 180000);

    // A new scan replaces the old one (deleted files disappear).
    final other = MediaEntry.fromMap(row(2, 'Other'), MediaKind.audio);
    await db.replaceKind(MediaKind.audio, [other]);
    expect(await db.allOfKind(MediaKind.audio), [other]);
    expect(await db.allOfKind(MediaKind.video), [clip]);

    await pumpEventQueue();
    expect(seen.last, [other]);
  });

  test('an empty scan empties the list', () async {
    final db = testDatabase();
    addTearDown(db.close);
    await db.replaceKind(MediaKind.audio, [MediaEntry.fromMap(row(1, 'a'), MediaKind.audio)]);
    await db.replaceKind(MediaKind.audio, const []);
    expect(await db.allOfKind(MediaKind.audio), isEmpty);
  });
}
