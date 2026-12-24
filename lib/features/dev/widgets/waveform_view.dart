import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Draws peaks (0..1) as mirrored bars. Fits any number of peaks into the width.
class WaveformView extends StatelessWidget {
  const WaveformView({super.key, required this.peaks, this.height = 96});

  final Float32List peaks;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _WavePainter(peaks, scheme.primary, scheme.outlineVariant)),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.color, this.lineColor);

  final Float32List peaks;
  final Color color;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = lineColor);
    if (peaks.isEmpty) return;
    final bars = math.min(peaks.length, size.width ~/ 2);
    final paint = Paint()
      ..color = color
      ..strokeWidth = math.max(1, size.width / bars - 1)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < bars; i++) {
      final from = i * peaks.length ~/ bars;
      final to = math.max(from + 1, (i + 1) * peaks.length ~/ bars);
      var peak = 0.0;
      for (var j = from; j < to; j++) {
        if (peaks[j] > peak) peak = peaks[j];
      }
      final x = (i + 0.5) * size.width / bars;
      final h = math.max(1.0, peak.clamp(0.0, 1.0) * mid);
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.peaks != peaks || old.color != color;
}
