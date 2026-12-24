import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../utils/formatters.dart';
import '../logic/wave_bars.dart';
import '../providers/editor_controller.dart';

/// The big waveform of the editor: the zoomed part of the result, the selection, the Start / End handles and the
/// playhead. Tap = move the playhead. Drag a handle = move that mark. Drag elsewhere = scroll. Pinch = zoom.
class WaveView extends ConsumerStatefulWidget {
  const WaveView({super.key, this.height = 168});

  final double height;

  @override
  ConsumerState<WaveView> createState() => _WaveViewState();
}

class _WaveViewState extends ConsumerState<WaveView> {
  /// How close (pixels) a finger must be to grab a handle.
  static const double grab = 28;

  Marker? _dragging;
  Duration _panWinStart = Duration.zero;
  double _panStartX = 0;
  double _lastScale = 1;
  Duration _lastDrag = Duration.zero;

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(editorProvider);
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final count = (width / 4).floor().clamp(10, 400);
        final bars = view.isReady
            ? waveBars(
                edit: view.edit,
                peaksBySource: view.peaks,
                from: view.winStart,
                to: view.winStart + view.winLength,
                count: count,
                details: view.details,
              )
            : List<double>.filled(count, 0);
        final c = ref.read(editorProvider.notifier);

        Duration timeAt(double x) {
          final f = (x / width).clamp(0.0, 1.0);
          return view.winStart + view.winLength * f;
        }

        double xOf(Duration t) => view.winLength.inMicroseconds == 0
            ? 0
            : (t - view.winStart).inMicroseconds / view.winLength.inMicroseconds * width;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label:
                  'Waveform. Start ${formatDuration(view.selStart, tenths: true)}, '
                  'end ${formatDuration(view.selEnd, tenths: true)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => c.seekTo(timeAt(d.localPosition.dx)),
                onScaleStart: (d) {
                  _lastScale = 1;
                  _dragging = null;
                  if (d.pointerCount == 1) {
                    final x = d.localFocalPoint.dx;
                    final ds = (x - xOf(view.selStart)).abs();
                    final de = (x - xOf(view.selEnd)).abs();
                    if (ds < grab || de < grab) _dragging = ds <= de ? Marker.start : Marker.end;
                  }
                  _panWinStart = view.winStart;
                  _panStartX = d.localFocalPoint.dx;
                },
                onScaleUpdate: (d) {
                  final now = ref.read(editorProvider);
                  if (d.pointerCount >= 2) {
                    _dragging = null;
                    final factor = d.scale / _lastScale;
                    _lastScale = d.scale;
                    c.zoomBy(factor, timeAt(d.localFocalPoint.dx));
                    return;
                  }
                  final marker = _dragging;
                  if (marker != null) {
                    _lastDrag = timeAt(d.localFocalPoint.dx);
                    c.setMarker(marker, _lastDrag, quiet: true);
                    return;
                  }
                  final dx = d.localFocalPoint.dx - _panStartX;
                  c.showFrom(_panWinStart - now.winLength * (dx / width));
                },
                onScaleEnd: (_) {
                  final marker = _dragging;
                  _dragging = null;
                  if (marker != null) c.setMarker(marker, _lastDrag);
                },
                child: CustomPaint(
                  size: Size(width, widget.height),
                  painter: _WavePainter(
                    bars: bars,
                    selA: xOf(view.selStart),
                    selB: xOf(view.selEnd),
                    playX: xOf(view.playhead),
                    activeStart: view.active == Marker.start,
                    accent: scheme.primary,
                    muted: scheme.onSurfaceVariant.withValues(alpha: 0.55),
                    soft: scheme.primary.withValues(alpha: 0.16),
                    playColor: scheme.onSurface,
                    background: scheme.surfaceContainerLow,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            _Ruler(start: view.winStart, length: view.winLength),
          ],
        );
      },
    );
  }
}

class _Ruler extends StatelessWidget {
  const _Ruler({required this.start, required this.length});

  final Duration start;
  final Duration length;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          // Fewer times on narrow phones, so they never crowd.
          final marks = box.maxWidth < 360 ? 3 : 5;
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < marks; i++)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(formatDuration(start + length * (i / (marks - 1))), style: style),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.bars,
    required this.selA,
    required this.selB,
    required this.playX,
    required this.activeStart,
    required this.accent,
    required this.muted,
    required this.soft,
    required this.playColor,
    required this.background,
  });

  final List<double> bars;
  final double selA;
  final double selB;
  final double playX;
  final bool activeStart;
  final Color accent;
  final Color muted;
  final Color soft;
  final Color playColor;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(12)), Paint()..color = background);

    final a = selA.clamp(0.0, size.width);
    final b = selB.clamp(0.0, size.width);
    if (b > a) canvas.drawRect(Rect.fromLTRB(a, 0, b, size.height), Paint()..color = soft);

    // Bars, mirrored around the middle; inside the selection in the accent colour.
    final mid = size.height / 2;
    final step = size.width / bars.length;
    final barWidth = (step * 0.6).clamp(1.0, 6.0);
    final on = Paint()..color = accent;
    final off = Paint()..color = muted;
    for (var i = 0; i < bars.length; i++) {
      final x = step * (i + 0.5);
      final h = (2 + bars[i].clamp(0.0, 1.0) * (size.height * 0.42));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, mid), width: barWidth, height: h * 2),
          const Radius.circular(2),
        ),
        x >= selA && x <= selB ? on : off,
      );
    }

    // Handles: a line and a grip (the active one is bigger).
    void handle(double x, bool active, bool top) {
      if (x < -1 || x > size.width + 1) return;
      canvas.drawRect(Rect.fromLTWH(x - 1.5, 0, 3, size.height), Paint()..color = accent);
      final r = active ? 10.0 : 7.0;
      canvas.drawCircle(Offset(x, top ? r + 2 : size.height - r - 2), r, Paint()..color = accent);
    }

    handle(selA, activeStart, true);
    handle(selB, !activeStart, false);

    if (playX >= 0 && playX <= size.width) {
      canvas.drawRect(Rect.fromLTWH(playX - 1, 0, 2, size.height), Paint()..color = playColor);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.bars != bars ||
      old.selA != selA ||
      old.selB != selB ||
      old.playX != playX ||
      old.activeStart != activeStart ||
      old.accent != accent ||
      old.background != background;
}

/// The whole result, small, with the zoomed window marked. Tap or drag to move the window.
class WholeStrip extends ConsumerWidget {
  const WholeStrip({super.key, this.height = 40});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(editorProvider);
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final total = view.length;
        final bars = view.isReady
            ? waveBars(edit: view.edit, peaksBySource: view.peaks, from: Duration.zero, to: total, count: 60)
            : List<double>.filled(60, 0);
        double xOf(Duration t) => total.inMicroseconds == 0 ? 0 : t.inMicroseconds / total.inMicroseconds * width;
        void move(double x) {
          if (!view.isReady) return;
          final t = total * (x / width).clamp(0.0, 1.0);
          ref.read(editorProvider.notifier).showFrom(t - view.winLength * 0.5);
        }

        return Semantics(
          label: AppStrings.wholeFile,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => move(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
            child: CustomPaint(
              size: Size(width, height),
              painter: _StripPainter(
                bars: bars,
                selA: xOf(view.selStart),
                selB: xOf(view.selEnd),
                winA: xOf(view.winStart),
                winB: xOf(view.winStart + view.winLength),
                playX: xOf(view.playhead),
                accent: scheme.primary,
                muted: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                frame: scheme.onSurface,
                background: scheme.surfaceContainerLow,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StripPainter extends CustomPainter {
  _StripPainter({
    required this.bars,
    required this.selA,
    required this.selB,
    required this.winA,
    required this.winB,
    required this.playX,
    required this.accent,
    required this.muted,
    required this.frame,
    required this.background,
  });

  final List<double> bars;
  final double selA;
  final double selB;
  final double winA;
  final double winB;
  final double playX;
  final Color accent;
  final Color muted;
  final Color frame;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      Paint()..color = background,
    );
    final step = size.width / bars.length;
    final mid = size.height / 2;
    for (var i = 0; i < bars.length; i++) {
      final x = step * (i + 0.5);
      final h = 1.5 + bars[i].clamp(0.0, 1.0) * (size.height * 0.4);
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, mid), width: (step * 0.6).clamp(1.0, 4.0), height: h * 2),
        Paint()..color = x >= selA && x <= selB ? accent : muted,
      );
    }
    final window = Rect.fromLTRB(winA.clamp(0, size.width), 1, winB.clamp(0, size.width), size.height - 1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(window, const Radius.circular(6)),
      Paint()
        ..color = frame
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawRect(Rect.fromLTWH(playX - 0.75, 0, 1.5, size.height), Paint()..color = frame);
  }

  @override
  bool shouldRepaint(_StripPainter old) =>
      old.bars != bars ||
      old.selA != selA ||
      old.selB != selB ||
      old.winA != winA ||
      old.winB != winB ||
      old.playX != playX ||
      old.accent != accent;
}
