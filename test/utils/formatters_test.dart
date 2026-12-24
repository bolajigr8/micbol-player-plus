import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/utils/formatters.dart';

void main() {
  group('formatDuration', () {
    test('short times show m:ss', () {
      expect(formatDuration(Duration.zero), '0:00');
      expect(formatDuration(const Duration(seconds: 7)), '0:07');
      expect(formatDuration(const Duration(minutes: 4, seconds: 2)), '4:02');
      expect(formatDuration(const Duration(minutes: 59, seconds: 59)), '59:59');
    });

    test('an hour or more shows h:mm:ss', () {
      expect(formatDuration(const Duration(hours: 1)), '1:00:00');
      expect(formatDuration(const Duration(hours: 1, minutes: 5, seconds: 9)), '1:05:09');
      expect(formatDuration(const Duration(hours: 12, minutes: 30)), '12:30:00');
    });

    test('parts of a second are cut, not rounded up', () {
      expect(formatDuration(const Duration(seconds: 4, milliseconds: 999)), '0:04');
    });

    test('tenths for the editor boxes', () {
      expect(formatDuration(const Duration(minutes: 4, seconds: 2, milliseconds: 380), tenths: true), '4:02.3');
      expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 15), tenths: true), '1:02:15.0');
    });

    test('negative times show as zero', () {
      expect(formatDuration(const Duration(seconds: -5)), '0:00');
    });
  });

  group('parseTypedTime (D-14)', () {
    test('m:ss', () {
      expect(parseTypedTime('2:27'), const Duration(minutes: 2, seconds: 27));
      expect(parseTypedTime('47:30'), const Duration(minutes: 47, seconds: 30));
      expect(parseTypedTime('0:05'), const Duration(seconds: 5));
    });

    test('h:mm:ss', () {
      expect(parseTypedTime('1:02:15'), const Duration(hours: 1, minutes: 2, seconds: 15));
      expect(parseTypedTime('1:2:3'), const Duration(hours: 1, minutes: 2, seconds: 3));
    });

    test('plain seconds and big minutes', () {
      expect(parseTypedTime('90'), const Duration(seconds: 90));
      expect(parseTypedTime('90:00'), const Duration(hours: 1, minutes: 30));
    });

    test('parts of a second', () {
      expect(parseTypedTime('47:30.5'), const Duration(minutes: 47, seconds: 30, milliseconds: 500));
      expect(parseTypedTime('1:02:15.25'), const Duration(hours: 1, minutes: 2, seconds: 15, milliseconds: 250));
    });

    test('spaces around are ignored', () {
      expect(parseTypedTime('  3:05 '), const Duration(minutes: 3, seconds: 5));
    });

    test('not a time gives null', () {
      for (final bad in ['', 'abc', '1:75', '1:60', '1::2', '1:2:3:4', ':30', '3:', '-1:00', '1:00.', '2,5']) {
        expect(parseTypedTime(bad), isNull, reason: '"$bad" should not be accepted');
      }
    });

    test('what is shown can be typed back', () {
      for (final d in const [
        Duration(seconds: 7),
        Duration(minutes: 4, seconds: 2),
        Duration(hours: 1, minutes: 5, seconds: 9),
      ]) {
        expect(parseTypedTime(formatDuration(d)), d);
      }
    });
  });

  test('formatSize reads like the phone\'s Files app', () {
    expect(formatSize(0), '0 B');
    expect(formatSize(999), '999 B');
    expect(formatSize(850000), '850 KB');
    expect(formatSize(999600), '1.0 MB');
    expect(formatSize(4200000), '4.2 MB');
    expect(formatSize(1300000000), '1.3 GB');
  });

  test('formatDate is short and the same everywhere', () {
    expect(formatDate(DateTime(2026, 3, 5)), '5 Mar 2026');
    expect(formatDate(DateTime(2026, 12, 31)), '31 Dec 2026');
  });
}
