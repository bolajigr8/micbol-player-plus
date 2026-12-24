import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/media/media_entry.dart';
import 'package:micbol_player/features/library/data/library_rules.dart';
import 'package:micbol_player/features/player/data/error_gate.dart';
import 'package:micbol_player/utils/formatters.dart';

/// Phone test round 3 (2026-12-23): digits-only time boxes, folder order.
void main() {
  errorGateTests();

  group('time box: only digits, filled from the left (round 4)', () {
    test('the places follow the file length', () {
      expect(timePattern(const Duration(minutes: 3)), '#:##');
      expect(timePattern(const Duration(minutes: 47)), '##:##');
      expect(timePattern(const Duration(hours: 2, minutes: 42, seconds: 9)), '#:##:##');
      expect(timePattern(const Duration(hours: 11)), '##:##:##');
    });

    test('digits fill from the left, like writing it down', () {
      const p = '#:##:##';
      expect(fillTimeSlots('', p), '_:__:__');
      expect(fillTimeSlots('2', p), '2:__:__');
      expect(fillTimeSlots('2:4_:__', p), '2:4_:__');
      expect(fillTimeSlots('24209', p), '2:42:09');
      expect(fillTimeSlots('2:42:09', p), '2:42:09'); // the shown time, digits kept
      expect(fillTimeSlots('2:42:093', p), '2:42:09'); // no room: the extra digit is left out
      expect(fillTimeSlots('2:4:__', p), '2:4_:__'); // the last digit removed
      expect(fillTimeSlots('1a2', '#:##'), '1:2_'); // other characters are dropped
      expect(fillTimeSlots('1.', '##:##'), '01:__'); // a dot closes the group (no ":" on the number keyboard)
      expect(fillTimeSlots('1.3', '##:##'), '01:3_');
      expect(fillTimeSlots('2.4.09', '#:##:##'), '2:04:09');
      expect(fillTimeSlots('2.', '#:##:##'), '2:__:__'); // a dot after a full group changes nothing
      expect(fillTimeSlots('5', '##:##', firstMost: 47), '05:__'); // 5 can't start "47" minutes
      expect(fillTimeSlots('3', '##:##', firstMost: 47), '3_:__');
      expect(fillTimeSlots('3', '##:##:##', firstMost: 12), '03:__:__');
    });

    test('the cursor stays just after the last digit', () {
      expect(timeSlotsEnd('2:4_:__'), 3);
      expect(timeSlotsEnd('_:__:__'), 0);
      expect(timeSlotsEnd('2:42:09'), 7);
    });

    test('the current time is shown in the places', () {
      expect(timeInSlots(const Duration(minutes: 5), '#:##:##'), '0:05:00');
      expect(timeInSlots(const Duration(minutes: 5, seconds: 7), '##:##'), '05:07');
      expect(timeInSlots(const Duration(hours: 2, minutes: 42, seconds: 9), '#:##:##'), '2:42:09');
    });

    test('what the box shows becomes a time; empty places are 0, more than 59 is counted on', () {
      expect(durationFromDigits('3:34:34'), const Duration(hours: 3, minutes: 34, seconds: 34));
      expect(durationFromDigits('2:4_:__'), const Duration(hours: 2, minutes: 40));
      expect(durationFromDigits('1:75'), const Duration(minutes: 2, seconds: 15));
      expect(durationFromDigits('_:__'), Duration.zero);
    });
  });

  group('Videos tab folder order', () {
    MediaEntry video(String folder, int added) => MediaEntry(
      id: added,
      uri: 'content://v/$folder/$added',
      title: '$folder $added',
      displayName: '$folder$added.mp4',
      kind: MediaKind.video,
      durationMs: 60000,
      sizeBytes: 1000,
      dateAddedSec: added,
      folderPath: 'Movies/$folder/',
      mimeType: 'video/mp4',
    );
    final groups = groupEntries([
      video('Camera', 5),
      video('Camera', 6),
      video('Camera', 7),
      video('Downloads', 9),
      video('WhatsApp Video', 1),
      video('WhatsApp Video', 2),
    ], GroupType.folder);
    List<String> names(List<MediaGroup> g) => [for (final x in g) x.title];

    test('recently watched first, the others by name', () {
      expect(names(sortFolders(groups, FolderSort.recent, const [])), ['Camera', 'Downloads', 'WhatsApp Video']);
      expect(
        names(sortFolders(groups, FolderSort.recent, const ['Movies/WhatsApp Video/'])),
        ['WhatsApp Video', 'Camera', 'Downloads'],
      );
    });

    test('by name, newest video, most videos', () {
      expect(names(sortFolders(groups, FolderSort.name, const ['Movies/Downloads/'])), [
        'Camera',
        'Downloads',
        'WhatsApp Video',
      ]);
      expect(names(sortFolders(groups, FolderSort.newest, const [])), ['Downloads', 'Camera', 'WhatsApp Video']);
      expect(names(sortFolders(groups, FolderSort.most, const [])), ['Camera', 'WhatsApp Video', 'Downloads']);
    });
  });
}

/// Errors that don't stop the file (the phone's decoder refused, another took over) are not told.
void errorGateTests() {
  testWidgets('error gate: told only when the file does not move on', (tester) async {
    var told = 0;
    final gate = ErrorGate(() => told++);
    addTearDown(gate.dispose);
    gate.error(Duration.zero);
    await tester.pump(const Duration(seconds: 1));
    gate.position(const Duration(seconds: 1)); // plays on
    await tester.pump(const Duration(seconds: 3));
    expect(told, 0);

    gate
      ..newItem()
      ..error(Duration.zero)
      ..error(Duration.zero);
    await tester.pump(const Duration(seconds: 3));
    expect(told, 1, reason: 'stuck: told once');
    gate.error(Duration.zero);
    await tester.pump(const Duration(seconds: 3));
    expect(told, 1, reason: 'once per file');

    gate
      ..newItem()
      ..error(Duration.zero)
      ..newItem(); // left before it ever moved
    expect(told, 2);
  });
}
