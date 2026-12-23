import 'dart:math';

import 'package:flutter/material.dart';

/// Christmas decorations to paint over any scenery: falling snow, a snowy
/// ground with a decorated tree, and fairy lights along the top.
class ChristmasPainter extends CustomPainter {
  const ChristmasPainter();

  static const _lights = [
    Color(0xFFE53935),
    Color(0xFFFFC83D),
    Color(0xFF43A047),
    Color(0xFF42A5F5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final random = Random(24);
    _ground(canvas, size);
    _tree(
      canvas,
      Offset(size.width * 0.16, size.height * 0.95),
      min(size.shortestSide * 0.42, size.height * 0.4),
    );
    _snow(canvas, size, random);
    _fairyLights(canvas, size);
  }

  void _ground(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.92)
      ..quadraticBezierTo(
        size.width * 0.3,
        size.height * 0.87,
        size.width * 0.6,
        size.height * 0.93,
      )
      ..quadraticBezierTo(size.width * 0.8, size.height * 0.96, size.width, size.height * 0.91)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFF4F8FF));
  }

  /// A tree of [height] standing on [foot].
  void _tree(Canvas canvas, Offset foot, double height) {
    canvas.drawRect(
      Rect.fromCenter(
        center: foot.translate(0, -height * 0.06),
        width: height * 0.1,
        height: height * 0.14,
      ),
      Paint()..color = const Color(0xFF6D4C41),
    );
    final green = Paint()..color = const Color(0xFF1F6B3A);
    final snow = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = height * 0.025
      ..strokeCap = StrokeCap.round;
    // Bottom to top, so each layer lies over the one below it.
    for (final (bottom, top, half) in [(0.1, 0.55, 0.34), (0.35, 0.76, 0.26), (0.58, 0.94, 0.18)]) {
      final left = foot.translate(-height * half, -height * bottom);
      final right = foot.translate(height * half, -height * bottom);
      final tip = foot.translate(0, -height * top);
      canvas.drawPath(Path()..addPolygon([left, right, tip], true), green);
      canvas.drawLine(left, right, snow);
    }
    for (final (i, (x, y)) in const [
      (-0.18, 0.2),
      (0.02, 0.17),
      (0.19, 0.21),
      (-0.08, 0.33),
      (0.11, 0.43),
      (-0.09, 0.46),
      (0.05, 0.56),
      (-0.05, 0.67),
      (0.04, 0.76),
    ].indexed) {
      canvas.drawCircle(
        foot.translate(height * x, -height * y),
        height * 0.027,
        Paint()..color = _lights[i % _lights.length],
      );
    }
    _star(canvas, foot.translate(0, -height * 0.95), height * 0.08);
  }

  void _star(Canvas canvas, Offset center, double radius) {
    canvas.drawPath(
      Path()..addPolygon([
        for (var i = 0; i < 10; i++)
          center + Offset.fromDirection(-pi / 2 + i * pi / 5, i.isEven ? radius : radius * 0.45),
      ], true),
      Paint()..color = const Color(0xFFFFD54F),
    );
  }

  void _snow(Canvas canvas, Size size, Random random) {
    // As dense on a small card as on a full screen.
    final flakes = (size.width * size.height / 5000).clamp(20, 220).round();
    for (var i = 0; i < flakes; i++) {
      canvas.drawCircle(
        Offset(random.nextDouble() * size.width, random.nextDouble() * size.height),
        random.nextDouble() * 2.2 + 0.8,
        Paint()..color = Colors.white.withValues(alpha: 0.5 + random.nextDouble() * 0.5),
      );
    }
  }

  void _fairyLights(Canvas canvas, Size size) {
    final swags = max(2, (size.width / 220).round());
    final width = size.width / swags;
    final sag = min(22.0, size.height * 0.06);
    final cable = Path()..moveTo(0, 0);
    for (var i = 0; i < swags; i++) {
      cable.quadraticBezierTo((i + 0.5) * width, sag * 2, (i + 1) * width, 0);
    }
    canvas.drawPath(
      cable,
      Paint()
        ..color = const Color(0xFF1B4D2E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    const perSwag = 6;
    for (var i = 0; i < swags * perSwag; i++) {
      final t = (i % perSwag + 0.5) / perSwag;
      final bulb = Offset((i ~/ perSwag + t) * width, 4 * t * (1 - t) * sag + 4);
      final color = _lights[i % _lights.length];
      canvas
        ..drawCircle(
          bulb,
          8,
          Paint()
            ..color = color.withValues(alpha: 0.45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        )
        ..drawCircle(bulb, 3.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(ChristmasPainter oldDelegate) => false;
}
