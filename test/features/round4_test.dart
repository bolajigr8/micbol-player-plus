import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/features/notes/providers/notes_providers.dart';
import 'package:micbol_player/utils/formatters.dart';

/// Phone test round 4: extra checks on the time boxes, notes folders and folder names.
void main() {
  group('time boxes: random typing never breaks the box', () {
    const lengths = [
      Duration(minutes: 4, seconds: 10),
      Duration(minutes: 47),
      Duration(hours: 2, minutes: 42, seconds: 9),
      Duration(hours: 12, minutes: 5),
    ];

    /// What a typed key does to the box text, with the cursor where the box puts it (after the last digit).
    String press(String text, String key, String pattern, int firstMost) {
      final at = timeSlotsEnd(text);
      final String next;
      if (key == '⌫') {
        next = at == 0 ? text : text.substring(0, at - 1) + text.substring(at);
      } else {
        next = text.substring(0, at) + key + text.substring(at);
      }
      return fillTimeSlots(next, pattern, firstMost: firstMost);
    }

    for (final length in lengths) {
      test('file of $length', () {
        final pattern = timePattern(length);
        final firstMost = length.inHours >= 1 ? length.inHours : length.inMinutes;
        final random = Random(length.inSeconds);
        const keys = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '.', ',', ' ', '-', '⌫', '⌫'];
        for (var round = 0; round < 300; round++) {
          var text = fillTimeSlots('', pattern, firstMost: firstMost);
          for (var k = 0; k < 14; k++) {
            final key = keys[random.nextInt(keys.length)];
            text = press(text, key, pattern, firstMost);

            expect(text.length, pattern.length, reason: '"$text" for $pattern');
            for (var i = 0; i < pattern.length; i++) {
              if (pattern[i] == ':') {
                expect(text[i], ':', reason: 'colons stay: "$text"');
              } else {
                expect(RegExp(r'[0-9_]').hasMatch(text[i]), isTrue, reason: 'only digits or places: "$text"');
              }
            }
            // Inside a group: digits first, then empty places. A group that isn't full has only empty groups after it.
            final groups = text.split(':');
            var open = false;
            for (final g in groups) {
              expect(RegExp(r'^[0-9]*_*$').hasMatch(g), isTrue, reason: 'group "$g" in "$text"');
              if (open) expect(g.replaceAll('_', ''), isEmpty, reason: 'nothing after an unfinished group: "$text"');
              if (g.contains('_')) open = true;
            }
            expect(timeSlotsEnd(text), inInclusiveRange(0, text.length));
            expect(() => durationFromDigits(text), returnsNormally);
          }
        }
      });
    }

    test('deleting goes back one digit at a time', () {
      const pattern = '#:##:##';
      var text = fillTimeSlots('24209', pattern, firstMost: 2);
      expect(text, '2:42:09');
      final shown = <String>[];
      for (var i = 0; i < 5; i++) {
        text = press(text, '⌫', pattern, 2);
        shown.add(text);
      }
      expect(shown, ['2:42:0_', '2:42:__', '2:4_:__', '2:__:__', '_:__:__']);
    });

    test('a value from the box always matches what it shows', () {
      for (final (typed, pattern, most, expected) in [
        ('2', '#:##:##', 2, const Duration(hours: 2)),
        ('24', '#:##:##', 2, const Duration(hours: 2, minutes: 40)),
        ('1.05', '#:##:##', 2, const Duration(hours: 1, minutes: 5)), // the dot is the ":"
        ('1.5', '#:##:##', 2, const Duration(hours: 1, minutes: 50)), // shown as 1:5_ — written as it is read
        ('1.5', '##:##', 47, const Duration(minutes: 1, seconds: 50)), // the dot closes "1" → 01
        ('5.3', '##:##', 47, const Duration(minutes: 5, seconds: 30)),
        ('5', '##:##', 47, const Duration(minutes: 5)),
        ('45', '##:##', 47, const Duration(minutes: 45)),
        ('1205', '##:##:##', 12, const Duration(hours: 12, minutes: 5)),
        ('3', '#:##', 4, const Duration(minutes: 3)),
      ]) {
        final text = fillTimeSlots(typed, pattern, firstMost: most);
        expect(durationFromDigits(text), expected, reason: '$typed → $text');
      }
    });

    test('the time shown on focus reads back as the same time', () {
      for (final length in lengths) {
        final pattern = timePattern(length);
        for (final value in [Duration.zero, const Duration(seconds: 59), length ~/ 2, length]) {
          final shown = timeInSlots(value, pattern);
          expect(shown.length, pattern.length, reason: '$value in $pattern');
          expect(durationFromDigits(shown), Duration(seconds: value.inSeconds), reason: shown);
        }
      }
    });
  });

  group('notes folders in the database', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> clip(int folder, int number, {int minutes = 1}) => db.addSavedClip(
      uri: 'content://n/$folder/$number',
      name: 'Talk $number',
      duration: Duration(minutes: minutes),
      sizeBytes: 10,
      inMusic: true,
      isNotes: true,
      folderId: folder,
      folderNumber: number,
    );

    test('the same name three times gets (2) and (3); upper/lower case counts as the same', () async {
      final a = await db.addNotesFolder('Average');
      final b = await db.addNotesFolder('average');
      final c = await db.addNotesFolder('  Average  ');
      final names = {for (final f in await db.watchNotesFolders().first) f.id: f.name};
      expect([names[a], names[b], names[c]], ['Average', 'average (2)', 'Average (3)']);
    });

    test('numbers go on after the highest, even when one in the middle was removed', () async {
      final f = await db.addNotesFolder('Series');
      expect(await db.nextFolderNumber(f), 1);
      await clip(f, 1);
      await clip(f, 2);
      await clip(f, 3);
      final two = (await db.watchFolderClips(f).first)[1];
      await db.removeSavedClip(two.id);
      expect(await db.nextFolderNumber(f), 4);
      expect((await db.watchFolderClips(f).first).map((c) => c.folderNumber), [1, 3]);
    });

    test('count and length per folder; an empty folder shows 0', () async {
      final full = await db.addNotesFolder('Full');
      final empty = await db.addNotesFolder('Empty');
      await clip(full, 1, minutes: 5);
      await clip(full, 2, minutes: 7);
      final folders = {for (final f in await db.watchNotesFolders().first) f.id: f};
      expect(folders[full]!.count, 2);
      expect(folders[full]!.length, const Duration(minutes: 12));
      expect(folders[empty]!.count, 0);
      expect(folders[empty]!.length, Duration.zero);
    });

    test('folders of different series never mix their audio', () async {
      final a = await db.addNotesFolder('A');
      final b = await db.addNotesFolder('B');
      await clip(a, 1);
      await clip(b, 1);
      await clip(b, 2);
      expect(await db.watchFolderClips(a).first, hasLength(1));
      expect(await db.watchFolderClips(b).first, hasLength(2));
      expect(await db.nextFolderNumber(a), 2);
      expect(await db.nextFolderNumber(b), 3);
    });

    test('loose audio is found even behind more than 100 audios in folders', () async {
      final f = await db.addNotesFolder('Big');
      await db.addSavedClip(
        uri: 'content://loose',
        name: 'Loose',
        duration: const Duration(minutes: 1),
        sizeBytes: 1,
        inMusic: true,
        isNotes: true,
      );
      for (var n = 1; n <= 120; n++) {
        await clip(f, n);
      }
      final loose = await db.watchSavedClips(notes: true, looseOnly: true).first;
      expect(loose.map((c) => c.name), ['Loose']);
    });

    test('removing a folder keeps its audio, without a folder', () async {
      final f = await db.addNotesFolder('Gone');
      await clip(f, 1);
      await db.removeNotesFolder(f);
      final clips = await db.watchSavedClips(notes: true).first;
      expect(clips.single.folderId, isNull);
      expect(clips.single.folderNumber, isNull);
      expect(await db.notesFolderById(f), isNull);
    });
  });

  group('the folder in Music', () {
    test('a safe name; an empty or odd name still gives a folder', () {
      expect(notesMusicFolder('An enemy called average'), 'Notes/An enemy called average');
      expect(notesMusicFolder('Faith/Works: "part" one?'), 'Notes/Faith Works part one');
      expect(notesMusicFolder('..'), 'Notes/Notes');
      expect(notesMusicFolder('   '), 'Notes/Notes');
      expect(notesMusicFolder('a' * 200).length, lessThanOrEqualTo(6 + 80));
    });
  });
}
