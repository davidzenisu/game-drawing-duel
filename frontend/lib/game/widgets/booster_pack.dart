import 'dart:math';

import 'package:flutter/material.dart';

import '../rules/trading_post.dart';
import 'collectible_card.dart';

/// A Trading Post booster pack: a foil wrapper crimped shut at both ends,
/// in the colour of the week whose cards it holds, with that week's number
/// big on the front. A serrated seam runs under the top crimp: [rip] tears
/// it open from the left, the strip above it peeling up and the [glow] of
/// the cards inside leaking out of the tear as bright as [leak]; [fly] then
/// sends the torn off strip away.
class BoosterPack extends StatelessWidget {
  const BoosterPack({
    super.key,
    required this.width,
    this.week,
    this.rip = 0,
    this.fly = 0,
    this.leak = 0,
    this.glow = Colors.white,
  });

  final double width;

  /// The week whose cards the pack holds; none before the Trading Post opens.
  final int? week;
  final double rip;
  final double fly;
  final double leak;
  final Color glow;

  /// Height over width.
  static const aspect = 1.55;

  /// Where the seam runs, as a share of the height from the top.
  static const seam = 0.1;

  /// The crimp at the bottom, as a share of the height.
  static const _crimp = 0.06;

  /// The wrappers' colours, one week after another.
  static const colors = [
    Color(0xFFC62842),
    Color(0xFF2A5BD7),
    Color(0xFF1E9E6A),
    Color(0xFF7B3FD0),
    Color(0xFFE0741C),
    Color(0xFF138A9E),
    Color(0xFFC2307E),
    Color(0xFF3B3FA8),
  ];

  /// The wrapper's colour for [week]'s pack.
  static Color colorOf(int? week) => colors[((week ?? 1) - 1) % colors.length];

  double get height => width * aspect;

  @override
  Widget build(BuildContext context) {
    final color = colorOf(week);
    final h = height;
    final seamY = h * seam;
    final torn = rip.clamp(0.0, 1.0) * width;
    final text = TextStyle(
      fontFamily: CollectibleCard.font,
      color: Colors.white,
      fontWeight: FontWeight.w700,
      shadows: [Shadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: width * 0.03)],
    );
    // The strip: peeling up from the tear as it runs, then flying off.
    Widget strip(double from, double to) => ClipRect(
      clipper: _Span(from, to),
      child: CustomPaint(
        size: Size(width, h),
        painter: _StripPainter(color: color),
      ),
    );
    final peel = -min(0.55, rip * 1.1);
    return SizedBox(
      width: width,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BodyPainter(color: color, torn: torn, leak: leak, glow: glow),
            ),
          ),
          Positioned(
            top: seamY + h * 0.04,
            left: 0,
            right: 0,
            child: Text(
              'DRAWING DUEL',
              textAlign: TextAlign.center,
              style: text.copyWith(fontSize: width * 0.1, letterSpacing: width * 0.01),
            ),
          ),
          Positioned(
            top: h * 0.3,
            left: width * 0.22,
            right: width * 0.22,
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: width * 0.015,
                  ),
                  gradient: RadialGradient(
                    colors: [
                      Colors.white.withValues(alpha: 0.35),
                      Colors.white.withValues(alpha: 0.05),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: week == null
                      ? [Icon(Icons.style_rounded, color: Colors.white, size: width * 0.24)]
                      : [
                          Text(
                            'WEEK',
                            style: text.copyWith(
                              fontSize: width * 0.07,
                              letterSpacing: width * 0.01,
                            ),
                          ),
                          Text('$week', style: text.copyWith(fontSize: width * 0.24, height: 1)),
                        ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: h * (_crimp + 0.05),
            left: 0,
            right: 0,
            child: Column(
              children: [
                Text(
                  'TRADING CARDS',
                  style: text.copyWith(fontSize: width * 0.075, letterSpacing: width * 0.012),
                ),
                Text(
                  '${TradingPost.packSize} CARDS',
                  style: text.copyWith(fontSize: width * 0.05, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          if (fly < 1)
            Positioned.fill(
              child: Opacity(
                opacity: 1 - fly,
                child: Transform(
                  transform: Matrix4.identity()
                    ..translateByDouble(width * 0.9 * fly, -h * 0.5 * fly, 0, 1)
                    ..rotateZ(-0.9 * fly),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (torn < width) Positioned.fill(child: strip(torn, width)),
                      if (torn > 0)
                        Positioned.fill(
                          child: Transform(
                            // Peeling up about where the tear has got to.
                            transform: Matrix4.identity()
                              ..translateByDouble(torn, seamY, 0, 1)
                              ..rotateZ(peel)
                              ..translateByDouble(-torn, -seamY, 0, 1),
                            child: strip(0, torn),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Clips to the part of the pack between [from] and [to] across.
class _Span extends CustomClipper<Rect> {
  const _Span(this.from, this.to);

  final double from;
  final double to;

  @override
  Rect getClip(Size size) => Rect.fromLTRB(from, -size.height, to, size.height * 2);

  @override
  bool shouldReclip(_Span oldClipper) => oldClipper.from != from || oldClipper.to != to;
}

/// The foil: shades of [color] with a sheen across, a little like it
/// catches the light.
Shader _foil(Color color, Rect rect) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [
    Color.lerp(color, Colors.white, 0.3)!,
    color,
    Color.lerp(color, Colors.black, 0.3)!,
    color,
    Color.lerp(color, Colors.white, 0.2)!,
  ],
  stops: const [0, 0.3, 0.55, 0.8, 1],
).createShader(rect);

/// Ridges pressed into a crimp between [top] and [bottom].
void _ridges(Canvas canvas, Size size, double top, double bottom) {
  final step = size.width / 36;
  final light = Paint()
    ..color = Colors.white.withValues(alpha: 0.25)
    ..strokeWidth = step * 0.35;
  final dark = Paint()
    ..color = Colors.black.withValues(alpha: 0.2)
    ..strokeWidth = step * 0.35;
  for (var x = step / 2; x < size.width; x += step) {
    canvas.drawLine(Offset(x, top), Offset(x, bottom), light);
    canvas.drawLine(Offset(x + step / 2, top), Offset(x + step / 2, bottom), dark);
  }
}

/// A zigzag across [width] at [y], its teeth pointing by [depth].
void _teeth(Path path, double width, double y, double depth, {required bool rightwards}) {
  const count = 18;
  final step = width / count;
  for (var i = 1; i <= count; i++) {
    final x = rightwards ? i * step : width - i * step;
    final mid = rightwards ? x - step / 2 : x + step / 2;
    path
      ..lineTo(mid, y + depth)
      ..lineTo(x, y);
  }
}

/// The pack below its seam: torn raggedly as far as the tear has got.
class _BodyPainter extends CustomPainter {
  const _BodyPainter({
    required this.color,
    required this.torn,
    required this.leak,
    required this.glow,
  });

  final Color color;
  final double torn;
  final double leak;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final seamY = h * BoosterPack.seam;
    final crimpY = h * (1 - BoosterPack._crimp);
    final random = Random(3);
    final path = Path()..moveTo(0, seamY);
    // The torn edge is ragged; the rest hides under the strip.
    for (var x = 0.0; x < w; x += w / 40) {
      path.lineTo(x, seamY + (x < torn ? random.nextDouble() * w * 0.018 : 0));
    }
    path
      ..lineTo(w, seamY)
      ..lineTo(w, h - w * 0.02);
    _teeth(path, w, h - w * 0.02, w * 0.02, rightwards: false);
    path.close();
    final rect = Offset.zero & size;
    // Light leaking out of the tear.
    if (torn > 0 && leak > 0) {
      canvas.drawOval(
        Rect.fromLTRB(-w * 0.04, seamY - w * 0.12, torn + w * 0.04, seamY + w * 0.04),
        Paint()
          ..color = glow.withValues(alpha: 0.9 * leak.clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.07),
      );
    }
    canvas.drawShadow(path, Colors.black, w * 0.04, false);
    canvas.drawPath(path, Paint()..shader = _foil(color, rect));
    canvas.save();
    canvas.clipPath(path);
    // A sheen across the foil, and the sides folded round.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: const Alignment(-1, -0.6),
          end: const Alignment(1, 0.6),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.35),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0.3, 0.45, 0.6],
        ).createShader(rect),
    );
    for (final (from, to) in [(0.0, w * 0.05), (w, w * 0.95)]) {
      canvas.drawRect(
        Rect.fromLTRB(min(from, to), 0, max(from, to), h),
        Paint()
          ..shader = LinearGradient(
            colors: [Colors.black.withValues(alpha: 0.3), Colors.black.withValues(alpha: 0)],
          ).createShader(Rect.fromPoints(Offset(from, 0), Offset(to, 0))),
      );
    }
    _ridges(canvas, size, crimpY, h);
    canvas.drawLine(
      Offset(0, crimpY),
      Offset(w, crimpY),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..strokeWidth = w * 0.008,
    );
    // The inside, lit by the cards, through the tear.
    if (torn > 0 && leak > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, seamY - w * 0.02, torn, w * 0.05),
        Paint()
          ..color = glow.withValues(alpha: 0.8 * leak.clamp(0.0, 1.0))
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
      );
    }
    canvas.restore();
    // A frame printed on the front.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(w * 0.07, seamY + h * 0.025, w * 0.93, crimpY - h * 0.025),
        Radius.circular(w * 0.04),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_BodyPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.torn != torn ||
      oldDelegate.leak != leak ||
      oldDelegate.glow != glow;
}

/// The strip above the seam: crimped shut at the top, perforated along its
/// bottom edge where it tears off.
class _StripPainter extends CustomPainter {
  const _StripPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final seamY = size.height * BoosterPack.seam;
    final path = Path()..moveTo(0, w * 0.02);
    _teeth(path, w, w * 0.02, -w * 0.02, rightwards: true);
    path
      ..lineTo(w, seamY + w * 0.006)
      ..lineTo(0, seamY + w * 0.006)
      ..close();
    canvas.drawPath(path, Paint()..shader = _foil(color, Offset.zero & size));
    canvas.save();
    canvas.clipPath(path);
    _ridges(canvas, size, 0, seamY);
    canvas.restore();
    // The perforation it tears along.
    final hole = Paint()..color = Colors.black.withValues(alpha: 0.45);
    for (var x = w * 0.04; x < w; x += w * 0.04) {
      canvas.drawCircle(Offset(x, seamY - w * 0.008), w * 0.006, hole);
    }
    canvas.drawLine(
      Offset(0, seamY),
      Offset(w, seamY),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.5)
        ..strokeWidth = w * 0.004,
    );
  }

  @override
  bool shouldRepaint(_StripPainter oldDelegate) => oldDelegate.color != color;
}
