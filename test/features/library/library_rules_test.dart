import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/media/media_entry.dart';
import 'package:micbol_player/features/library/data/library_rules.dart';

import '../../helpers/fake_library.dart';

MediaEntry e(
  int id,
  String title, {
  String folder = 'Music/',
  String? artist,
  String? album,
  int? albumId,
  int durationMs = 180000,
  int size = 1000,
  int date = 100,
}) => MediaEntry.fromMap(
  row(
    id,
    title,
    folder: folder,
    artist: artist,
    album: album,
    albumId: albumId,
    durationMs: durationMs,
    sizeBytes: size,
    dateAddedSec: date,
  ),
  MediaKind.audio,
);

void main() {
  group('MediaEntry.fromMap', () {
    test('reads a full row', () {
      final entry = e(7, 'Morning song', folder: 'Music/WhatsApp Audio/', artist: 'Ade', album: 'Live', albumId: 3);
      expect(entry.id, 7);
      expect(entry.uri, 'content://media/external/audio/media/7');
      expect(entry.folderName, 'WhatsApp Audio');
      expect(entry.duration, const Duration(minutes: 3));
      expect(entry.key, 'audio:7');
    });

    test('missing title → file name without extension; <unknown> artist → null; 0 length → unknown', () {
      final entry = MediaEntry.fromMap({
        'id': 1,
        'displayName': 'rec_001.m4a',
        'title': '',
        'artist': '<unknown>',
        'durationMs': 0,
      }, MediaKind.audio);
      expect(entry.title, 'rec_001');
      expect(entry.artist, isNull);
      expect(entry.durationMs, isNull);
      expect(entry.folderPath, '');
      expect(entry.folderName, '');
    });

    test('WhatsApp voice notes are recognised (old and new folder places)', () {
      expect(e(1, 'a', folder: 'WhatsApp/Media/WhatsApp Voice Notes/202450/').isVoiceNote, isTrue);
      expect(
        e(
          2,
          'b',
          folder: 'Android/media/com.whatsapp.w4b/WhatsApp Business/Media/WhatsApp Business Voice Notes/2024/',
        ).isVoiceNote,
        isTrue,
      );
      expect(e(3, 'c', folder: 'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Audio/').isVoiceNote, isFalse);
    });
  });

  group('HideRules', () {
    final short = e(1, 'beep', durationMs: 4000);
    final unknownLength = MediaEntry.fromMap({'id': 2, 'title': 'odd', 'durationMs': null}, MediaKind.audio);
    final note = e(3, 'PTT', folder: 'WhatsApp/Media/WhatsApp Voice Notes/202401/');
    final old = e(4, 'old', folder: 'Music/Old/Sub/');
    final keep = e(5, 'keep');

    test('defaults hide short files and voice notes, keep unknown lengths', () {
      expect(const HideRules().apply([short, unknownLength, note, old, keep]), [unknownLength, old, keep]);
    });

    test('a hidden folder also hides its sub-folders', () {
      const rules = HideRules(hideShort: false, hideVoiceNotes: false, hiddenFolders: {'Music/Old/'});
      expect(rules.apply([short, note, old, keep]), [short, note, keep]);
    });

    test('exactly 30 seconds is not short', () {
      expect(const HideRules().hides(e(9, 'x', durationMs: 30000)), isFalse);
      expect(const HideRules().hides(e(9, 'x', durationMs: 29999)), isTrue);
    });
  });

  group('sorting', () {
    final a = e(1, 'apple', durationMs: 300000, size: 5, date: 30);
    final b = e(2, 'Banana', durationMs: 100000, size: 9, date: 10);
    final c = e(3, 'cherry', durationMs: 200000, size: 1, date: 20);

    test('by name ignores capitals', () {
      expect(sortEntries([c, b, a], SortOrder.music), [a, b, c]);
    });

    test('by date, length, size; reverse', () {
      expect(sortEntries([a, b, c], const SortOrder(SortField.dateAdded)), [b, c, a]);
      expect(sortEntries([a, b, c], const SortOrder(SortField.duration, descending: true)), [a, c, b]);
      expect(sortEntries([a, b, c], const SortOrder(SortField.size)), [c, a, b]);
    });

    test('ties keep name order', () {
      final x = e(4, 'x', size: 1);
      final w = e(5, 'w', size: 1);
      expect(sortEntries([x, w], const SortOrder(SortField.size, descending: true)), [w, x]);
    });

    test('SortOrder saves and reads back; bad text → fallback', () {
      const order = SortOrder(SortField.duration, descending: true);
      expect(SortOrder.parse(order.encode(), SortOrder.music), order);
      expect(SortOrder.parse('size:sideways', SortOrder.videos), SortOrder.videos);
      expect(SortOrder.parse(null, SortOrder.music), SortOrder.music);
    });
  });

  test('search: every word must match title, artist, album or folder', () {
    final s1 = e(1, 'Sunday service', artist: 'Choir', folder: 'Music/Church/');
    final s2 = e(2, 'Monday mix', artist: 'DJ Ade');
    expect(searchEntries([s1, s2], 'choir sunday'), [s1]);
    expect(searchEntries([s1, s2], 'CHURCH'), [s1]);
    expect(searchEntries([s1, s2], 'ade'), [s2]);
    expect(searchEntries([s1, s2], '   '), [s1, s2]);
    expect(searchEntries([s1, s2], 'zzz'), isEmpty);
  });

  group('grouping', () {
    test('folders by path (two "Audio" folders stay apart), sorted by name, root last', () {
      final groups = groupEntries([
        e(1, 'a', folder: 'WhatsApp/Media/WhatsApp Audio/'),
        e(2, 'b', folder: 'Download/'),
        e(3, 'c', folder: ''),
        e(4, 'd', folder: 'Music/Audio/'),
        e(5, 'e', folder: 'Recordings/Audio/'),
        e(6, 'f', folder: 'Download/'),
      ], GroupType.folder);
      expect(groups.map((g) => g.title), ['Audio', 'Audio', 'Download', 'WhatsApp Audio', '']);
      expect(groups[2].entries.map((x) => x.id), [2, 6]);
      expect(groups.first.key, 'Music/Audio/');
    });

    test('artists ignore capitals; unknown artist last', () {
      final groups = groupEntries([
        e(1, 'a', artist: 'Ade'),
        e(2, 'b', artist: 'ade'),
        e(3, 'c'),
        e(4, 'd', artist: 'Bola'),
      ], GroupType.artist);
      expect(groups.map((g) => g.title), ['Ade', 'Bola', '']);
      expect(groups.first.entries.length, 2);
    });

    test('albums by album id; newest file gives the picture', () {
      final groups = groupEntries([
        e(1, 'a', album: 'Live', albumId: 9, date: 5),
        e(2, 'b', album: 'Live', albumId: 9, date: 50),
        e(3, 'c', album: 'Live', albumId: 10),
      ], GroupType.album);
      expect(groups.length, 2);
      expect(groups.firstWhere((g) => g.key == '9').newest.id, 2);
      expect(groups.firstWhere((g) => g.key == '9').totalSizeBytes, 2000);
    });
  });
}
