/// Small rules of the player: resume, previous-restarts, speeds, boost, sleep timer. Pure Dart.
library;

/// "Continue where I stopped" is kept only for long files (talks, lectures, audiobooks, long mixes).
abstract final class ResumeRules {
  static const Duration minLength = Duration(minutes: 10);

  /// Closer than this to the start: nothing worth remembering.
  static const Duration ignoreStart = Duration(seconds: 30);

  /// Closer than this to the end: counts as finished (the point is removed).
  static const Duration finishedWithin = Duration(seconds: 30);

  /// Start a little earlier, so the person hears where they were.
  static const Duration rewindOnResume = Duration(seconds: 3);

  static bool tracks(Duration? length) => length != null && length >= minLength;

  static bool isFinished(Duration position, Duration length) => length - position <= finishedWithin;

  /// Where to start a file that has a saved point, or null to start at the beginning.
  static Duration? startFrom(Duration? saved, Duration? length) {
    if (saved == null || saved < ignoreStart) return null;
    if (length != null && length > Duration.zero && isFinished(saved, length)) return null;
    final start = saved - rewindOnResume;
    return start.isNegative ? Duration.zero : start;
  }

  /// Should the current position be saved (true) or the saved point removed (false)?
  static bool shouldSave(Duration position, Duration length) =>
      tracks(length) && position >= ignoreStart && !isFinished(position, length);
}

/// "Previous" restarts the song when more than this has played (like most players).
const Duration previousRestartsAfter = Duration(seconds: 3);

/// −10 s / +30 s buttons (also in the notification).
const Duration rewindStep = Duration(seconds: 10);
const Duration forwardStep = Duration(seconds: 30);

const List<double> playbackSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];

/// Volume boost levels in percent (100 = normal). Above 100 the sound may crackle on loud songs; the screen says so.
const List<int> boostLevels = [100, 150, 200];

/// "×1.25", "×1", "×0.75".
String speedLabel(double speed) {
  final text = speed == speed.roundToDouble() ? speed.toStringAsFixed(0) : speed.toString();
  return '×$text';
}

/// Sleep timer choice: after a number of minutes, or at the end of the current song.
class SleepTimer {
  const SleepTimer.after(Duration this.duration, DateTime this.startedAt) : endOfItem = false;
  const SleepTimer.endOfItem() : duration = null, startedAt = null, endOfItem = true;

  final Duration? duration;
  final DateTime? startedAt;
  final bool endOfItem;

  DateTime? get endsAt => duration == null ? null : startedAt!.add(duration!);

  Duration? remaining(DateTime now) {
    final end = endsAt;
    if (end == null) return null;
    final left = end.difference(now);
    return left.isNegative ? Duration.zero : left;
  }
}

const List<int> sleepMinutes = [5, 15, 30, 45, 60, 90];

/// A–B repeat: both points set and B after A.
class AbLoop {
  const AbLoop({this.a, this.b});

  final Duration? a;
  final Duration? b;

  bool get isActive => a != null && b != null && b! > a!;

  /// Tapping the A-B button: 1st sets A, 2nd sets B (if after A, else moves A), 3rd clears.
  AbLoop tap(Duration now) {
    if (a == null) return AbLoop(a: now);
    if (b == null) return now > a! ? AbLoop(a: a, b: now) : AbLoop(a: now);
    return const AbLoop();
  }
}

/// Videos (phone test round 1): EVERY video remembers where it stopped, like other video players.
/// Short clips use shorter margins so a 40-second WhatsApp video still works.
abstract final class VideoResumeRules {
  static const Duration ignoreStart = Duration(seconds: 5);
  static const Duration rewindOnResume = Duration(seconds: 2);

  static bool tracks(Duration? length) => length != null && length > Duration.zero;

  /// The last 3 % (between 2 and 20 seconds) counts as watched to the end.
  static Duration finishedWithin(Duration length) {
    final ms = (length.inMilliseconds * 0.03).round().clamp(2000, 20000);
    return Duration(milliseconds: ms);
  }

  static bool isFinished(Duration position, Duration length) => length - position <= finishedWithin(length);

  static Duration? startFrom(Duration? saved, Duration? length) {
    if (saved == null || saved < ignoreStart) return null;
    if (length != null && length > Duration.zero && isFinished(saved, length)) return null;
    final start = saved - rewindOnResume;
    return start.isNegative ? Duration.zero : start;
  }

  static bool shouldSave(Duration position, Duration length) =>
      tracks(length) && position >= ignoreStart && !isFinished(position, length);

  /// How far the thin bar under a video picture goes (0–1), or null = no bar.
  static double? progress(Duration? saved, Duration? length) {
    if (saved == null || length == null || length <= Duration.zero || saved < ignoreStart) return null;
    return (saved.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
  }
}

/// The bookmark button is "on" when a bookmark is this close to the playing moment; tapping it then removes it.
const Duration bookmarkNear = Duration(seconds: 5);

/// The bookmark (id) near [position] among [positions] (id → place), or null.
int? bookmarkNearby(Map<int, Duration> positions, Duration position) {
  int? best;
  Duration? bestGap;
  for (final MapEntry(key: id, value: at) in positions.entries) {
    final gap = (at - position).abs();
    if (gap <= bookmarkNear && (bestGap == null || gap < bestGap)) {
      best = id;
      bestGap = gap;
    }
  }
  return best;
}
