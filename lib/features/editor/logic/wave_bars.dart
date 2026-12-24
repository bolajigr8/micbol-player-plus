/// Turns the files' waveforms ("peaks": loudest value per block, 0..1) into bars for the editor's RESULT timeline.
/// Pure Dart, unit-tested.
library;

import 'edit_list.dart';

/// A closer look at one stretch of a file ([from]–[to]), used while zoomed in.
class WaveDetail {
  const WaveDetail(this.from, this.to, this.peaks);

  final Duration from;
  final Duration to;
  final List<double> peaks;

  bool covers(Duration a, Duration b) => peaks.isNotEmpty && from <= a && to >= b && to > from;

  /// How many peaks fall in [a]–[b].
  double pointsIn(Duration a, Duration b) => peaks.length * (b - a).inMicroseconds / (to - from).inMicroseconds;
}

/// Peaks asked for one zoomed stretch; below [enoughPeaks] on the screen a closer look is worth it.
const int detailBuckets = 1200;
const int enoughPeaks = 250;

/// [count] bars for result time [from]–[to]; each bar = the loudest peak inside it.
/// [peaksBySource][i] = peaks of `edit.sources[i]` (null while still being read → 0).
List<double> waveBars({
  required EditState edit,
  required List<List<double>?> peaksBySource,
  required Duration from,
  required Duration to,
  required int count,
  List<WaveDetail?> details = const [],
}) {
  final out = List<double>.filled(count < 0 ? 0 : count, 0);
  final span = to - from;
  if (count <= 0 || span <= Duration.zero) return out;
  final spanUs = span.inMicroseconds;
  for (var i = 0; i < count; i++) {
    final t0 = from + Duration(microseconds: spanUs * i ~/ count);
    final t1 = from + Duration(microseconds: spanUs * (i + 1) ~/ count);
    var v = 0.0;
    for (final piece in edit.pieces(t0, t1)) {
      final detail = piece.source < details.length ? details[piece.source] : null;
      final close = detail != null && detail.covers(piece.start, piece.end);
      final peaks = close ? detail.peaks : (piece.source < peaksBySource.length ? peaksBySource[piece.source] : null);
      if (peaks == null || peaks.isEmpty) continue;
      final zero = close ? detail.from.inMicroseconds : 0;
      final total = close
          ? (detail.to - detail.from).inMicroseconds
          : edit.sources[piece.source].duration.inMicroseconds;
      if (total <= 0) continue;
      var a = ((piece.start.inMicroseconds - zero) * peaks.length) ~/ total;
      var b = (((piece.end.inMicroseconds - zero) * peaks.length) + total - 1) ~/ total; // round up
      if (a >= peaks.length) a = peaks.length - 1;
      if (b <= a) b = a + 1;
      if (b > peaks.length) b = peaks.length;
      for (var k = a; k < b; k++) {
        if (peaks[k] > v) v = peaks[k];
      }
    }
    out[i] = v;
  }
  return out;
}

/// How many peak blocks to ask for: about 20 per second, at most 20,000. (The phone listens to at most 600 places of
/// a file longer than a minute; zooming in reads that stretch again, see [WaveDetail].)
int bucketsFor(Duration length) {
  final wanted = length.inMilliseconds ~/ 50;
  if (wanted < 200) return 200;
  if (wanted > 20000) return 20000;
  return wanted;
}
