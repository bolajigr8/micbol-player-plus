// Time display and typed-time reading. Pure Dart (no Flutter) so it is unit-tested fast.

/// Shows a length of time the way the app does: `0:07`, `4:02`, `1:05:09` (CLAUDE.md rule 10).
/// With [tenths] (editor Start/End boxes): `4:02.3`. Negative times show as `0:00`.
String formatDuration(Duration duration, {bool tenths = false}) {
  final ms = duration.isNegative ? 0 : duration.inMilliseconds;
  final totalSeconds = ms ~/ 1000;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  final base = hours > 0 ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds' : '$minutes:$seconds';
  return tenths ? '$base.${(ms % 1000) ~/ 100}' : base;
}

final RegExp _typedTime = RegExp(r'^(\d+)(?::(\d{1,2}))?(?::(\d{1,2}))?(?:\.(\d{1,3}))?$');

/// The empty places of a time box for a file of [length] (phone test round 4): `#:##:##` for 1–9 hours,
/// `##:##:##` from 10 hours, `##:##` from 10 minutes, else `#:##`.
String timePattern(Duration length) {
  if (length.inHours >= 10) return '##:##:##';
  if (length.inHours >= 1) return '#:##:##';
  if (length.inMinutes >= 10) return '##:##';
  return '#:##';
}

/// An empty place in a time box.
const String timeSlot = '_';

/// Only digits are typed into a time box and they fill it **from the left**, like writing it down: on a 2:42:09 video
/// "2" → "2:__:__", "24" → "2:4_:__", "24209" → "2:42:09". The ":" stay in place; digits that don't fit are left out.
/// A dot, comma, space or dash (the number keyboard has no ":") closes the group: "1." → "01:__". When the first
/// group has two places and the first digit can't start it ([firstMost] = the file's whole hours or minutes, e.g. "5"
/// on a 47-minute file), it counts as "05".
String fillTimeSlots(String text, String pattern, {int? firstMost}) {
  final sizes = pattern.split(':').map((g) => g.length).toList();
  final groups = [for (final _ in sizes) StringBuffer()];
  var g = 0;
  for (final c in text.split('')) {
    if (g >= sizes.length) break;
    final isDigit = c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
    if (isDigit) {
      if (groups[g].length == sizes[g]) {
        g++;
        if (g >= sizes.length) break;
      }
      if (g == 0 && sizes[0] == 2 && groups[0].isEmpty && firstMost != null && int.parse(c) * 10 > firstMost) {
        groups[0].write('0');
      }
      groups[g].write(c);
    } else if ('., -'.contains(c) && groups[g].isNotEmpty && groups[g].length < sizes[g]) {
      final typed = groups[g].toString();
      groups[g]
        ..clear()
        ..write(typed.padLeft(sizes[g], '0'));
      g++;
    }
  }
  return [
    for (var i = 0; i < sizes.length; i++) groups[i].toString().padRight(sizes[i], timeSlot),
  ].join(':');
}

/// [value] written in the places of [pattern] ("0:05:00" for 5 minutes in an hour-long file).
String timeInSlots(Duration value, String pattern) {
  final groups = pattern.split(':');
  final secs = value.inSeconds;
  final parts = groups.length == 3 ? [secs ~/ 3600, secs ~/ 60 % 60, secs % 60] : [secs ~/ 60, secs % 60];
  return [
    for (var i = 0; i < groups.length; i++) '${parts[i]}'.padLeft(groups[i].length, '0'),
  ].join(':');
}

/// Where the cursor goes: just after the last typed digit.
int timeSlotsEnd(String text) {
  for (var i = text.length - 1; i >= 0; i--) {
    final c = text.codeUnitAt(i);
    if (c >= 48 && c <= 57) return i + 1;
  }
  return 0;
}

/// The time in a box: empty places count as 0 ("2:4_:__" = 2:40:00); more than 59 is fine ("1:75" = 2:15).
Duration durationFromDigits(String text) {
  final parts = text.replaceAll(timeSlot, '0').split(':').map((p) => int.tryParse(p) ?? 0).toList();
  var seconds = 0;
  for (final p in parts) {
    seconds = seconds * 60 + p;
  }
  return Duration(seconds: seconds);
}

/// Reads a time the user typed in a Start/End box (D-14). Returns `null` when it is not a time.
///
/// Accepted: `2:27` (m:ss), `1:02:15` (h:mm:ss), `90` (seconds), each with optional `.5` / `.25`.
/// The first number may be any size (`90:00` = 1:30:00); later numbers must be below 60.
Duration? parseTypedTime(String input) {
  final match = _typedTime.firstMatch(input.trim());
  if (match == null) return null;

  final parts = <int>[
    int.parse(match.group(1)!),
    if (match.group(2) != null) int.parse(match.group(2)!),
    if (match.group(3) != null) int.parse(match.group(3)!),
  ];
  for (var i = 1; i < parts.length; i++) {
    if (parts[i] >= 60) return null;
  }

  final seconds = switch (parts.length) {
    1 => parts[0],
    2 => parts[0] * 60 + parts[1],
    _ => parts[0] * 3600 + parts[1] * 60 + parts[2],
  };
  final fraction = match.group(4);
  final millis = fraction == null ? 0 : int.parse(fraction.padRight(3, '0'));
  return Duration(seconds: seconds, milliseconds: millis);
}

/// File size the way people read it: `850 KB`, `4.2 MB`, `1.3 GB` (1 KB = 1000 bytes, like Android's Files app).
String formatSize(int bytes) {
  if (bytes < 1000) return '${bytes < 0 ? 0 : bytes} B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1000;
  var unit = 0;
  while (value >= 999.5 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  final text = value >= 100 || unit == 0 ? value.round().toString() : value.toStringAsFixed(1);
  return '$text ${units[unit]}';
}

const List<String> _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A short date that reads the same everywhere: `5 Mar 2026`.
String formatDate(DateTime date) => '${date.day} ${_months[date.month - 1]} ${date.year}';
