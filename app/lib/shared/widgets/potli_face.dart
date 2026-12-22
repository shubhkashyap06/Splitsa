/// Potli — the money pouch with a face. Splitsa's mascot and the voice
/// assistant. Drawn in code, so it stays sharp at any size.
library;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class PotliFace extends StatelessWidget {
  const PotliFace({super.key, this.size = 48, this.listening = false});

  final double size;

  /// Opens the mouth while the microphone is on.
  final bool listening;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _PotliPainter(listening: listening),
    ),
  );
}

class _PotliPainter extends CustomPainter {
  const _PotliPainter({required this.listening});
  final bool listening;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 100×100 grid.
    canvas.scale(size.width / 100, size.height / 100);

    final fill = Paint()..color = AppColors.sun;
    final solid = Paint()..color = AppColors.ink;
    final line = Paint()
      ..color = AppColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final pouch = Path()
      ..moveTo(50, 30)
      ..cubicTo(22, 36, 9, 61, 13, 77)
      ..cubicTo(16, 91, 31, 95, 50, 95)
      ..cubicTo(69, 95, 84, 91, 87, 77)
      ..cubicTo(91, 61, 78, 36, 50, 30)
      ..close();
    final frill = Path()
      ..moveTo(50, 31)
      ..cubicTo(40, 25, 30, 21, 27, 8)
      ..cubicTo(36, 14, 42, 9, 50, 14)
      ..cubicTo(58, 9, 64, 14, 73, 8)
      ..cubicTo(70, 21, 60, 25, 50, 31)
      ..close();
    for (final shape in [pouch, frill]) {
      canvas
        ..drawPath(shape, fill)
        ..drawPath(shape, line);
    }

    // The string.
    canvas
      ..drawLine(const Offset(36, 31), const Offset(64, 31), line)
      ..drawLine(const Offset(62, 32), const Offset(74, 41), line)
      ..drawLine(const Offset(60, 33), const Offset(65, 45), line);

    // The face.
    for (final x in const [38.0, 62.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 63), width: 9, height: 15),
        solid,
      );
    }
    if (listening) {
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(50, 81), width: 13, height: 11),
        solid,
      );
    } else {
      canvas.drawPath(
        Path()
          ..moveTo(42, 78)
          ..cubicTo(46, 83, 54, 83, 58, 78),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_PotliPainter old) => old.listening != listening;
}
