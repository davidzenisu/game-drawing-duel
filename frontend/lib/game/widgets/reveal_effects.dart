import 'dart:math';

import 'package:flutter/material.dart';

import '../../platform/buzz.dart';
import '../rules/models.dart';
import '../sound.dart';

// What the reveals of hero pulls and of Trading Post packs share: landing,
// tearing open, shaking and bursting into light.

/// How long the phone buzzes as a box or pack opens: the rarer the best
/// pull inside, the longer and so the heavier.
Duration openingBuzzFor(Rarity rarity) =>
    Duration(milliseconds: const [150, 300, 500, 800][rarity.index]);

/// How long the phone buzzes as a cut starts, and at each eighth of it: long
/// enough to feel strong, and at a quick swipe to run into one another.
const cutStartBuzz = Duration(milliseconds: 100);
const cuttingBuzz = Duration(milliseconds: 80);

/// How long a box or pack takes to drop in and land, before it can be
/// torn open.
const landTime = Duration(milliseconds: 650);

/// How far above its place a landing box is at [t] of its landing: it drops
/// in and lands with two small bounces.
double dropAt(double t) => -560 * (1 - Curves.bounceOut.transform(t));

/// Plays the landing thud as a landing box first touches down
/// ([Curves.bounceOut]'s first bounce), not when skipped straight down.
void thudOnLanding(AnimationController land) {
  var heard = false;
  land.addListener(() {
    if (heard || land.value < 1 / 2.75) return;
    heard = true;
    if (land.isAnimating) sound.boxLands();
  });
}

/// The light peeking out of a cut [cut] that far: white, turning to the
/// [rarest] pull's colour only towards the end.
Color peekLight(double cut, Color rarest) => Color.lerp(
  Colors.white,
  rarest,
  Curves.easeIn.transform(const Interval(0.75, 1).transform(cut)),
)!;

/// How far a cut box shakes at [charge] of its build-up: harder the rarer
/// the best card inside.
double buildUpShake(double charge, Rarity rarity) =>
    sin(charge * pi * 18) * charge * (1 + rarity.index * 2.5);

/// Cutting a box's tape (or ripping a pack's seam) open by swiping along it,
/// left to right: the phone buzzes as the cut starts and runs, the tape
/// tears as loud as the finger is fast, and once it's through, it snaps free
/// and [onCut].
class TapeCut {
  TapeCut(this.onCut);

  final VoidCallback onCut;
  double progress = 0;

  /// The tearing, while the finger is on the tape.
  SoundLoop? _tearing;

  /// Whether a finger is on the tape.
  bool cutting = false;

  bool get done => progress >= 1;

  /// How far a cut goes before it's through: the last bit cuts itself, so
  /// a swipe that falls a little short still opens the box.
  static const through = 0.9;

  /// Cuts [dx] further along a tape [length] long on screen.
  void drag(double dx, double length) {
    if (done || dx <= 0) return;
    final before = progress;
    progress = min(1, progress + dx / length);
    if (progress >= through) progress = 1;
    if (before == 0) {
      buzz(cutStartBuzz);
    } else if ((progress * 8).floor() > (before * 8).floor()) {
      buzz(cuttingBuzz);
    }
    // A full swipe across in about half a second tears at full volume.
    (_tearing ??= sound.tapeTearing())?.volume = (dx / length / 0.03).clamp(0.3, 1.0);
    if (done) {
      cutting = false;
      _silence();
      sound.tapeCut();
      onCut();
    }
  }

  /// The finger left the tape.
  void release() {
    cutting = false;
    _tearing?.volume = 0;
  }

  void _silence() {
    _tearing?.stop();
    _tearing = null;
  }

  /// Skips the cutting.
  void skip() {
    progress = 1;
    _silence();
  }

  /// Cutting on its own, from the keyboard.
  AnimationController? _auto;

  /// Cuts the tape all the way through on its own, like a full swipe across
  /// a tape [length] long (from the keyboard), calling [changed] as it goes.
  void cutThrough(
    TickerProvider vsync, {
    required double Function() length,
    required VoidCallback changed,
  }) {
    if (done || _auto != null) return;
    cutting = true;
    _auto =
        AnimationController(
            vsync: vsync,
            duration: const Duration(milliseconds: 450),
            value: progress,
          )
          ..addListener(() {
            final tape = length();
            drag((_auto!.value - progress) * tape, tape);
            changed();
          })
          ..forward();
  }

  void dispose() {
    _auto?.dispose();
    _silence();
  }
}

/// A soft glow in the rarity's colour behind a reveal, and the ring (and
/// for rare ones the sparkles) it bursts into.
class RevealGlow extends CustomPainter {
  RevealGlow({
    required this.color,
    required this.intensity,
    required this.burst,
    required this.sparkle,
  });

  final Color color;
  final double intensity;
  final double burst;
  final bool sparkle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      size.shortestSide * (0.2 + 0.25 * intensity),
      Paint()
        ..color = color.withValues(alpha: 0.6 * intensity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60),
    );
    if (burst > 0 && burst < 1) {
      canvas.drawCircle(
        center,
        size.shortestSide * 0.6 * burst,
        Paint()
          ..color = color.withValues(alpha: 1 - burst)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 10 * (1 - burst),
      );
      if (sparkle) {
        final random = Random(7);
        final dot = Paint()..color = Colors.white.withValues(alpha: 1 - burst);
        for (var i = 0; i < 40; i++) {
          final a = random.nextDouble() * 2 * pi;
          final d = size.shortestSide * (0.15 + random.nextDouble() * 0.5) * burst;
          canvas.drawCircle(center + Offset(cos(a), sin(a)) * d, 2 + random.nextDouble() * 3, dot);
        }
      }
    }
  }

  @override
  bool shouldRepaint(RevealGlow oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.intensity != intensity ||
      oldDelegate.burst != burst ||
      oldDelegate.sparkle != sparkle;
}
