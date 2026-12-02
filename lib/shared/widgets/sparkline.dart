import 'package:flutter/material.dart';

/// Normalises [values] to painter coordinates — never emits NaN: a
/// single sample has no span to divide by, so it anchors at x=0.
List<Offset> sparklinePoints(List<double> values, double max, Size size) => [
  for (var i = 0; i < values.length; i++)
    Offset(
      values.length > 1 ? size.width * i / (values.length - 1) : 0,
      size.height - (values[i] / max) * size.height,
    ),
];

/// Minimal sparkline painter — one polyline normalised to [max].
/// Shared by the per-VM monitor card and the dashboard fleet card.
class SparklinePainter extends CustomPainter {
  SparklinePainter(this.values, {required this.max, this.color});
  final List<double> values;
  final double max;
  final Color? color;

  @override
  void paint(Canvas canvas, Size size) {
    if (max <= 0 || values.isEmpty) return;
    final paint = Paint()
      ..color = color ?? const Color(0xFF4C9AFF)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final points = sparklinePoints(values, max, size);
    if (points.length == 1) {
      canvas.drawCircle(points.first, 1.5, paint..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(SparklinePainter old) =>
      old.values != values || old.max != max || old.color != color;
}
