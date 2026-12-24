/// The audio editor's edit list (S5). Pure Dart (no Flutter), heavily unit-tested.
///
/// The source files are never changed (CLAUDE.md rule 3). An edit is a list of [Segment]s — pieces of one or more
/// source files played one after the other — plus fades and a volume for the whole result. "Keep this part" and
/// "Cut this out" work on the RESULT's timeline (what the person sees and hears), so they can be repeated.
library;

/// A file taking part in the edit (the one opened, plus any joined ones).
class EditSource {
  const EditSource({required this.uri, required this.title, required this.duration, this.isVideo = false});

  final String uri;
  final String title;
  final Duration duration;

  /// Only its sound is used.
  final bool isVideo;

  @override
  bool operator ==(Object other) =>
      other is EditSource && other.uri == uri && other.duration == duration && other.title == title;

  @override
  int get hashCode => Object.hash(uri, duration, title);
}

/// [start]–[end] of source number [source].
class Segment {
  const Segment(this.source, this.start, this.end);

  final int source;
  final Duration start;
  final Duration end;

  Duration get length => end - start;

  @override
  bool operator ==(Object other) =>
      other is Segment && other.source == source && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(source, start, end);

  @override
  String toString() => 'Segment($source, ${start.inMilliseconds}–${end.inMilliseconds})';
}

/// Where a moment of the result comes from.
class SourcePoint {
  const SourcePoint(this.segment, this.source, this.position);

  /// Index in [EditState.segments].
  final int segment;

  /// Index in [EditState.sources].
  final int source;
  final Duration position;
}

/// One piece for the exporter (Kotlin): a part of a file with its own fades and volume.
class ExportSpec {
  const ExportSpec({
    required this.uri,
    required this.start,
    required this.end,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.gain = 1.0,
  });

  final String uri;
  final Duration start;
  final Duration end;
  final Duration fadeIn;
  final Duration fadeOut;

  /// 1.0 = unchanged.
  final double gain;

  Duration get length => end - start;
}

/// Why an edit was refused. The screen turns these into kind words.
enum EditProblem { tooShort, nothingLeft, outside }

class EditRefused implements Exception {
  const EditRefused(this.problem);

  final EditProblem problem;

  @override
  String toString() => 'EditRefused($problem)';
}

/// Fade choices offered (seconds).
const List<int> fadeChoicesSeconds = [0, 1, 2, 3, 5, 10];

/// Volume choices offered (1.0 = as it is).
const List<double> volumeChoices = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// A selection shorter than this can't be kept or cut (a mis-tap).
const Duration minSelection = Duration(milliseconds: 100);

/// Tiny fade at every edge that is not a file's real start/end: no click where the sound was cut.
const Duration autoFade = Duration(milliseconds: 10);

/// WhatsApp Status takes up to this much audio.
const Duration whatsappStatusLimit = Duration(seconds: 90);

class EditState {
  const EditState({
    required this.sources,
    required this.segments,
    this.fadeIn = Duration.zero,
    this.fadeOut = Duration.zero,
    this.volume = 1.0,
  });

  /// The whole of [source], unchanged.
  factory EditState.open(EditSource source) =>
      EditState(sources: [source], segments: [Segment(0, Duration.zero, source.duration)]);

  final List<EditSource> sources;
  final List<Segment> segments;
  final Duration fadeIn;
  final Duration fadeOut;
  final double volume;

  Duration get length => segments.fold(Duration.zero, (sum, s) => sum + s.length);

  /// Still exactly the file that was opened.
  bool get isUnchanged =>
      sources.length == 1 &&
      segments.length == 1 &&
      segments.first.start == Duration.zero &&
      segments.first.end == sources.first.duration &&
      fadeIn == Duration.zero &&
      fadeOut == Duration.zero &&
      volume == 1.0;

  /// Where moment [t] of the result comes from. [t] at (or past) the very end = the end of the last segment.
  SourcePoint locate(Duration t) {
    var offset = Duration.zero;
    for (var i = 0; i < segments.length; i++) {
      final s = segments[i];
      if (t < offset + s.length || i == segments.length - 1) {
        final inside = t - offset;
        final clamped = inside < Duration.zero ? Duration.zero : (inside > s.length ? s.length : inside);
        return SourcePoint(i, s.source, s.start + clamped);
      }
      offset += s.length;
    }
    throw StateError('An edit always has at least one segment');
  }

  /// Start of segment [index] on the result's timeline.
  Duration segmentStart(int index) {
    var offset = Duration.zero;
    for (var i = 0; i < index && i < segments.length; i++) {
      offset += segments[i].length;
    }
    return offset;
  }

  /// Result time of [position] inside segment [index].
  Duration timelineOf(int index, Duration position) {
    final s = segments[index];
    final inside = position < s.start ? Duration.zero : (position > s.end ? s.length : position - s.start);
    return segmentStart(index) + inside;
  }

  /// The pieces of segments that make up result time [a]–[b] (also used to draw the waveform).
  List<Segment> pieces(Duration a, Duration b) {
    final out = <Segment>[];
    var offset = Duration.zero;
    for (final s in segments) {
      final from = offset;
      final to = offset + s.length;
      offset = to;
      final lo = a > from ? a : from;
      final hi = b < to ? b : to;
      if (hi > lo) out.add(Segment(s.source, s.start + (lo - from), s.start + (hi - from)));
    }
    return out;
  }

  void _check(Duration a, Duration b) {
    if (a < Duration.zero || b > length || b <= a) throw const EditRefused(EditProblem.outside);
    if (b - a < minSelection) throw const EditRefused(EditProblem.tooShort);
  }

  /// "Keep this part": only result time [a]–[b] stays.
  EditState keep(Duration a, Duration b) {
    _check(a, b);
    return _with(_merge(pieces(a, b)));
  }

  /// "Cut this out": result time [a]–[b] is removed, the rest joins up.
  EditState cutOut(Duration a, Duration b) {
    _check(a, b);
    final rest = [...pieces(Duration.zero, a), ...pieces(b, length)];
    if (rest.fold(Duration.zero, (sum, s) => sum + s.length) < minSelection) {
      throw const EditRefused(EditProblem.nothingLeft);
    }
    return _with(_merge(rest));
  }

  /// "Join a file": the whole of [source] is added at the end.
  EditState join(EditSource source) {
    final index = sources.indexOf(source);
    if (index >= 0) return _with([...segments, Segment(index, Duration.zero, source.duration)]);
    return EditState(
      sources: [...sources, source],
      segments: [...segments, Segment(sources.length, Duration.zero, source.duration)],
      fadeIn: fadeIn,
      fadeOut: fadeOut,
      volume: volume,
    );
  }

  EditState withFades({Duration? fadeIn, Duration? fadeOut}) => EditState(
    sources: sources,
    segments: segments,
    fadeIn: fadeIn ?? this.fadeIn,
    fadeOut: fadeOut ?? this.fadeOut,
    volume: volume,
  );

  EditState withVolume(double volume) =>
      EditState(sources: sources, segments: segments, fadeIn: fadeIn, fadeOut: fadeOut, volume: volume);

  EditState _with(List<Segment> segments) =>
      EditState(sources: sources, segments: segments, fadeIn: fadeIn, fadeOut: fadeOut, volume: volume);

  /// Neighbours that continue each other in the same file become one segment (no needless join).
  static List<Segment> _merge(List<Segment> list) {
    final out = <Segment>[];
    for (final s in list) {
      if (out.isNotEmpty && out.last.source == s.source && out.last.end == s.start) {
        out[out.length - 1] = Segment(s.source, out.last.start, s.end);
      } else {
        out.add(s);
      }
    }
    return out;
  }

  /// The pieces to save. [limit] keeps only the first part of the result (WhatsApp Status).
  /// Fades: the person's fade in / out go on the first / last piece (no longer than half of it); every other edge
  /// that isn't a file's real start or end gets a tiny [autoFade] so there's no click.
  /// No fades and normal volume: the sound can be copied as it is ([ExportQuality.original]).
  bool get isPlain => fadeIn == Duration.zero && fadeOut == Duration.zero && volume == 1;

  /// [exact]: without the tiny automatic fades at the cuts (for copying).
  List<ExportSpec> exportSpecs({Duration? limit, bool exact = false}) {
    final parts = limit != null && limit < length ? pieces(Duration.zero, limit) : segments;
    final out = <ExportSpec>[];
    for (var i = 0; i < parts.length; i++) {
      final s = parts[i];
      final source = sources[s.source];
      if (exact) {
        out.add(ExportSpec(uri: source.uri, start: s.start, end: s.end));
        continue;
      }
      final half = s.length * 0.5;
      Duration fadeInHere;
      Duration fadeOutHere;
      if (i == 0 && fadeIn > Duration.zero) {
        fadeInHere = fadeIn < half ? fadeIn : half;
      } else {
        fadeInHere = s.start > Duration.zero ? _small(autoFade, half) : Duration.zero;
      }
      if (i == parts.length - 1 && fadeOut > Duration.zero) {
        fadeOutHere = fadeOut < half ? fadeOut : half;
      } else {
        fadeOutHere = s.end < source.duration ? _small(autoFade, half) : Duration.zero;
      }
      out.add(
        ExportSpec(uri: source.uri, start: s.start, end: s.end, fadeIn: fadeInHere, fadeOut: fadeOutHere, gain: volume),
      );
    }
    return out;
  }

  static Duration _small(Duration a, Duration b) => a < b ? a : b;
}

/// Undo / redo: a list of edit states and where we are in it. Immutable.
class EditHistory {
  const EditHistory._(this.states, this.index);

  factory EditHistory.start(EditState first) => EditHistory._([first], 0);

  /// How many steps can be undone.
  static const int maxSteps = 50;

  final List<EditState> states;
  final int index;

  EditState get current => states[index];
  bool get canUndo => index > 0;
  bool get canRedo => index < states.length - 1;

  /// A new step; anything that was undone is forgotten.
  EditHistory push(EditState next) {
    final kept = [...states.take(index + 1), next];
    final overflow = kept.length - (maxSteps + 1);
    return overflow > 0
        ? EditHistory._(kept.sublist(overflow), kept.length - overflow - 1)
        : EditHistory._(kept, kept.length - 1);
  }

  EditHistory undo() => canUndo ? EditHistory._(states, index - 1) : this;
  EditHistory redo() => canRedo ? EditHistory._(states, index + 1) : this;
}

/// Save quality (AAC). Plain names in the app: Same as the original · Small (for WhatsApp) · Normal · High.
enum ExportQuality {
  /// The sound is copied as it is: no loss, and hours of sound in seconds. 192 = when a file can't be copied.
  original(192),
  small(64),
  normal(128),
  high(256);

  const ExportQuality(this.kbps);

  final int kbps;

  /// About how big the file will be.
  int estimateBytes(Duration length) => (kbps * 1000 / 8 * length.inMilliseconds / 1000).round() + 4096;
}

/// A name for the new file: "<title> (part)", without characters Android refuses, never empty.
String suggestedClipName(String title) {
  final base = cleanFileName(title);
  return base.isEmpty ? 'My clip' : '$base (part)';
}

/// Removes characters that can't be in a file name and trims it to a sensible length.
String cleanFileName(String name) {
  var s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.toLowerCase().endsWith('.m4a')) s = s.substring(0, s.length - 4).trim();
  if (s.length > 80) s = s.substring(0, 80).trim();
  while (s.startsWith('.')) {
    s = s.substring(1).trim();
  }
  return s;
}
