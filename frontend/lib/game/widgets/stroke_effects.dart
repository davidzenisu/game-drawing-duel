import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../rules/models.dart';
import '../rules/upgrades.dart';
import 'sketch_canvas.dart';

Color elementColor(ElementKind element) => switch (element) {
  ElementKind.fire => AppPalette.elementFire,
  ElementKind.ice => AppPalette.elementIce,
  ElementKind.storm => AppPalette.elementStorm,
};

/// The colour the light, outline and echo glow in: the element's while the
/// element effect is shown, otherwise [accent], so switching the element off
/// takes its colour away too.
Color glowColor(Iterable<UpgradeEffect> effects, ElementKind? element, Color accent) =>
    element != null && effects.contains(UpgradeEffect.element) ? elementColor(element) : accent;

/// Renders a sketch with the upgrade effects applied to its brush strokes
/// and fills, a fill like a stroke along its outline that's filled in:
/// ink shadows, a sticker outline, glowing lines, elemental particles rising
/// off the strokes, energy flowing along them, glitter, afterimages, a
/// breathing sway and a golden shimmer.
///
/// While they animate, the blurred layers (the ink shadow, afterimages,
/// light and element glow) are drawn once per size into images, so a frame
/// only moves and fades them instead of blurring every stroke again.
class EffectSketchView extends StatefulWidget {
  const EffectSketchView({
    super.key,
    required this.sketch,
    required this.effects,
    this.element,
    this.accent = AppPalette.rarityHero,
    this.animate = true,
  });

  final Sketch sketch;
  final List<UpgradeEffect> effects;
  final ElementKind? element;

  /// Glow colour when no element was chosen.
  final Color accent;

  /// Plays the effects. Off, they show as one still frame, painted once:
  /// for grids, where many cards show at once.
  final bool animate;

  /// Where in the effects' loop a still frame shows them: the light
  /// glowing, the shimmer on the ink.
  static const stillFrame = 0.4;

  @override
  State<EffectSketchView> createState() => _EffectSketchViewState();
}

class _EffectSketchViewState extends State<EffectSketchView> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  late _StrokeSamples _samples = _StrokeSamples(widget.sketch);
  final _layers = _BlurLayers();

  bool get _animated =>
      widget.animate && widget.effects.any((e) => e != UpgradeEffect.shadow && e != UpgradeEffect.outline);

  @override
  void initState() {
    super.initState();
    if (_animated) _controller.repeat();
  }

  @override
  void didUpdateWidget(EffectSketchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sketch != widget.sketch) _samples = _StrokeSamples(widget.sketch);
    if (oldWidget.sketch != widget.sketch ||
        oldWidget.element != widget.element ||
        oldWidget.accent != widget.accent ||
        !listEquals(oldWidget.effects, widget.effects)) {
      _layers.clear();
    }
    if (_animated && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_animated && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _layers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animated = _animated;
    if (animated) _layers.devicePixelRatio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _EffectPainter(
          animation: animated || widget.animate
              ? _controller
              : const AlwaysStoppedAnimation(EffectSketchView.stillFrame),
          sketch: widget.sketch,
          samples: _samples,
          // A still frame is painted once: no need to keep images of it.
          layers: animated ? _layers : null,
          effects: widget.effects.toSet(),
          element: widget.element,
          accent: widget.accent,
        ),
      ),
    );
  }
}

/// Points along all strokes and fill outlines, normalised, used to emit
/// particles.
class _StrokeSamples {
  _StrokeSamples(Sketch sketch) : marks = [...sketch.layered] {
    final all = <Offset>[];
    void sample(List<Offset> points) {
      for (var i = 0; i < points.length; i++) {
        if (i == 0 || (points[i] - all.last).distance > 0.02) all.add(points[i]);
      }
    }

    for (final mark in marks) {
      switch (mark) {
        case Stroke(:final points):
          sample(points);
          ends.addAll([points.first, points.last]);
        case Fill(:final contours):
          contours.forEach(sample);
      }
    }
    // Keep painting cheap for busy drawings.
    final step = max(1, all.length ~/ 90);
    points = [for (var i = 0; i < all.length; i += step) all[i]];
  }

  /// The sketch's marks in the order they're painted, see [Sketch.layered].
  final List<SketchMark> marks;
  late final List<Offset> points;
  final List<Offset> ends = [];

  Size? _pathSize;
  List<Path> _paths = const [];
  List<List<ui.PathMetric>>? _metrics;

  /// The marks' paths at [size], built by [build] once per size.
  List<Path> paths(Size size, Path Function(SketchMark mark) build) {
    if (size != _pathSize) {
      _pathSize = size;
      _paths = [for (final mark in marks) build(mark)];
      _metrics = null;
    }
    return _paths;
  }

  /// The metrics of the last [paths], for effects running along them.
  List<List<ui.PathMetric>> get metrics => _metrics ??= [for (final path in _paths) path.computeMetrics().toList()];
}

/// The blurred layers of an [EffectSketchView], each drawn once into an
/// image at its size, then drawn moved and faded every frame.
enum _Layer { shadow, echo, light, glow }

class _BlurLayers {
  final _images = <_Layer, ui.Image>{};
  Size? _size;
  double _devicePixelRatio = 1;

  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    clear();
    _devicePixelRatio = value;
  }

  static const _maxPixels = 1024;

  /// Room around the card for what glows beyond it.
  static double _margin(Size size) => size.width * 0.15 + 24;

  /// The [kind] layer at [size], drawn by [draw] the first time.
  ui.Image image(_Layer kind, Size size, void Function(Canvas canvas) draw) {
    if (size != _size) {
      clear();
      _size = size;
    }
    return _images[kind] ??= _rasterize(size, draw);
  }

  ui.Image _rasterize(Size size, void Function(Canvas canvas) draw) {
    final margin = _margin(size);
    // Blurred, a layer needs no more than this many pixels across.
    final ratio = min(_devicePixelRatio, _maxPixels / (max(size.width, size.height) + 2 * margin));
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(ratio)
      ..translate(margin, margin);
    draw(canvas);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(
        ((size.width + 2 * margin) * ratio).ceil(),
        ((size.height + 2 * margin) * ratio).ceil(),
      );
    } finally {
      picture.dispose();
    }
  }

  /// Draws [image] over a card of [size], moved by [offset], [opacity]
  /// times as opaque.
  void paint(Canvas canvas, ui.Image image, Size size, {Offset offset = Offset.zero, double opacity = 1}) {
    final margin = _margin(size);
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(offset.dx - margin, offset.dy - margin, size.width + 2 * margin, size.height + 2 * margin),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0))
        ..filterQuality = FilterQuality.medium,
    );
  }

  void clear() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    _size = null;
  }
}

class _EffectPainter extends CustomPainter {
  _EffectPainter({
    required this.animation,
    required this.sketch,
    required this.samples,
    required this.layers,
    required this.effects,
    required this.element,
    required this.accent,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Sketch sketch;
  final _StrokeSamples samples;

  /// The images of the blurred layers, or null to blur the strokes straight
  /// onto the canvas.
  final _BlurLayers? layers;
  final Set<UpgradeEffect> effects;
  final ElementKind? element;
  final Color accent;

  Color get _glow => glowColor(effects, element, accent);

  static const _glitter = [
    AppPalette.brushPink,
    AppPalette.rarityLegend,
    AppPalette.elementIce,
    AppPalette.brushPurple,
  ];

  /// Stable pseudo random value in [0, 1) per index.
  double _hash(int i) {
    final v = sin(i * 12.9898) * 43758.5453;
    return v - v.floorToDouble();
  }

  Path _path(Stroke stroke, Size size) {
    final points = [for (final p in stroke.points) Offset(p.dx * size.width, p.dy * size.height)];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    if (points.length == 1) return path..lineTo(points.first.dx + 0.1, points.first.dy);
    for (var i = 1; i < points.length - 1; i++) {
      final mid = Offset.lerp(points[i], points[i + 1], 0.5)!;
      path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
    }
    return path..lineTo(points.last.dx, points.last.dy);
  }

  /// How wide effects take a fill's outline to be, relative to the canvas
  /// width: the middle brush size.
  static const _fillEdge = 0.016;

  /// The widest a stroke counts as for its effects, so those of the biggest
  /// brush size stay as wide as the next size's around it.
  static const _effectWidth = 0.035;

  /// How wide an effect drawn [factor] times as wide as [mark] is: a stroke
  /// at most [_effectWidth] wide is simply [factor] times as wide, a wider
  /// one gets as much more or less as one of [_effectWidth]; a fill's outline
  /// counts as a line of [_fillEdge] around the area.
  double _lineWidth(SketchMark mark, double factor) {
    final (width, base) = switch (mark) {
      Stroke(:final width) => (width, min(width, _effectWidth)),
      Fill() => (0.0, _fillEdge),
    };
    return factor >= 1 ? width + (factor - 1) * base : base * factor;
  }

  Path _markPath(SketchMark mark, Size size) => switch (mark) {
    Stroke() => _path(mark, size),
    Fill() => fillPath(mark, size),
  };

  Paint _linePaint(SketchMark mark, Size size, {Color? color, double factor = 1, double blur = 0, Shader? shader}) {
    final paint = Paint()
      ..color = color ?? mark.color
      ..strokeWidth = _lineWidth(mark, factor) * size.width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..shader = shader;
    if (blur > 0) paint.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
    return paint;
  }

  /// Draws [mark] along [path], [widthFactor] times as wide (see
  /// [_lineWidth]). A fill is filled in and, wider, its outline drawn
  /// around it; thinner, only its outline is drawn.
  void _draw(
    Canvas canvas,
    Path path,
    SketchMark mark,
    Size size, {
    Color? color,
    double widthFactor = 1,
    double blur = 0,
    Shader? shader,
  }) {
    if (mark is Fill && widthFactor >= 1) {
      final fill = Paint()
        ..color = color ?? mark.color
        ..shader = shader;
      if (blur > 0) fill.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
      canvas.drawPath(path, fill);
      if (widthFactor == 1) return;
    }
    canvas.drawPath(path, _linePaint(mark, size, color: color, factor: widthFactor, blur: blur, shader: shader));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    final marks = samples.marks;
    final paths = samples.paths(size, (mark) => _markPath(mark, size));
    final pulse = 0.65 + 0.35 * sin(t * 2 * pi);

    // Alive: the whole drawing breathes and sways on its card.
    canvas.save();
    if (effects.contains(UpgradeEffect.alive)) {
      final center = size.center(Offset.zero);
      canvas
        ..translate(center.dx, center.dy + size.height * 0.4)
        ..rotate(sin(t * 2 * pi) * 0.035)
        ..scale(1 + 0.02 * sin(t * 4 * pi), 1 - 0.015 * sin(t * 4 * pi))
        ..translate(-center.dx, -center.dy - size.height * 0.4);
    }

    // Draws every mark in [color], [opacity] times as opaque: from the
    // [kind] layer's image while animating.
    void blurred(
      _Layer kind,
      Color color, {
      required double widthFactor,
      required double blur,
      Offset offset = Offset.zero,
      double opacity = 1,
    }) {
      void draw(Canvas canvas, double opacity) {
        for (final (i, mark) in marks.indexed) {
          _draw(
            canvas,
            paths[i],
            mark,
            size,
            color: color.withValues(alpha: color.a * opacity),
            widthFactor: widthFactor,
            blur: blur,
          );
        }
      }

      final layers = this.layers;
      if (layers == null || size.isEmpty || !size.isFinite) {
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
        draw(canvas, opacity);
        canvas.restore();
      } else {
        final image = layers.image(kind, size, (canvas) => draw(canvas, 1));
        layers.paint(canvas, image, size, offset: offset, opacity: opacity);
      }
    }

    // Shadow: the ink casts a soft shadow onto the cardboard.
    if (effects.contains(UpgradeEffect.shadow)) {
      blurred(
        _Layer.shadow,
        Colors.black.withValues(alpha: 0.35),
        widthFactor: 1.6,
        blur: 3,
        offset: Offset(size.width * 0.025, size.width * 0.035),
      );
    }

    // Echo: two glowing afterimages circle the drawing.
    if (effects.contains(UpgradeEffect.echo)) {
      for (var k = 0; k < 2; k++) {
        final angle = (t + k / 2) * 2 * pi;
        blurred(
          _Layer.echo,
          _glow.withValues(alpha: 0.45),
          widthFactor: 1.6,
          blur: 1.5,
          offset: Offset(cos(angle) * size.width * 0.045, sin(angle) * size.width * 0.03),
        );
      }
    }

    // Light: the strokes glow from behind.
    if (effects.contains(UpgradeEffect.light)) {
      blurred(_Layer.light, _glow.withValues(alpha: 0.55), widthFactor: 5, blur: 6, opacity: pulse);
    }

    // Outline: a sticker edge, white inside a rim of the accent colour.
    if (effects.contains(UpgradeEffect.outline)) {
      for (final (i, mark) in marks.indexed) {
        _draw(canvas, paths[i], mark, size, color: _glow, widthFactor: 4);
      }
      for (final (i, mark) in marks.indexed) {
        _draw(canvas, paths[i], mark, size, color: Colors.white, widthFactor: 2.8);
      }
    }

    // Element: the ink itself burns, freezes or crackles.
    final hasElement = effects.contains(UpgradeEffect.element) && element != null;
    final storming = hasElement && element == ElementKind.storm && (t * 14).floor().isEven;
    if (hasElement) {
      final strength = effects.contains(UpgradeEffect.aura) ? 1.0 : 0.75;
      // At its brightest while storming, dimmer and pulsing otherwise.
      blurred(
        _Layer.glow,
        _glow.withValues(alpha: 0.95 * strength),
        widthFactor: 3.2,
        blur: 3,
        opacity: storming ? 1 : 0.7 * pulse / 0.95,
      );
    }

    // The drawing itself.
    for (final (i, mark) in marks.indexed) {
      _draw(canvas, paths[i], mark, size);
    }
    if (hasElement && element == ElementKind.fire) {
      // A flickering ember core inside every line.
      for (final (i, mark) in marks.indexed) {
        final flicker = 0.5 + 0.5 * sin(t * 2 * pi * 3 + i);
        _draw(
          canvas,
          paths[i],
          mark,
          size,
          color: Color.lerp(AppPalette.elementFire, AppPalette.elementFireCore, flicker)!,
          widthFactor: 0.45,
        );
      }
    }
    if (storming) {
      for (final (i, mark) in marks.indexed) {
        _draw(canvas, paths[i], mark, size, color: Colors.white.withValues(alpha: 0.85), widthFactor: 0.4);
      }
    }
    if (element == ElementKind.ice && hasElement) {
      for (final (i, mark) in marks.indexed) {
        _draw(canvas, paths[i], mark, size, color: Colors.white.withValues(alpha: 0.7), widthFactor: 0.35);
      }
    }

    // Aura: pulses of energy run along every stroke and outline.
    if (effects.contains(UpgradeEffect.aura)) {
      final metrics = samples.metrics;
      for (final (i, mark) in marks.indexed) {
        for (final metric in metrics[i]) {
          final length = metric.length;
          final start = ((t * 1.5 + _hash(i)) % 1.0) * length;
          final segment = metric.extractPath(start, min(length, start + max(12, length * 0.25)));
          canvas.drawPath(segment, _linePaint(mark, size, color: _glow, factor: 3, blur: 4));
          canvas.drawPath(segment, _linePaint(mark, size, color: Colors.white, factor: 1.2));
        }
      }
    }

    if (effects.contains(UpgradeEffect.element) && element != null) {
      switch (element!) {
        case ElementKind.fire:
          _paintFire(canvas, size, t, strong: effects.contains(UpgradeEffect.aura));
        case ElementKind.ice:
          _paintIce(canvas, size, t, strong: effects.contains(UpgradeEffect.aura));
        case ElementKind.storm:
          _paintStorm(canvas, size, t, strong: effects.contains(UpgradeEffect.aura));
      }
    }

    // Glitter: sparkles twinkle up and down the lines.
    if (effects.contains(UpgradeEffect.glitter)) {
      final points = samples.points;
      for (var i = 0; i < points.length; i += 2) {
        final phase = (t * 1.6 + _hash(i + 31)) % 1.0;
        final twinkle = max(0.0, sin(phase * 2 * pi));
        _sparkle(
          canvas,
          Offset(points[i].dx * size.width, points[i].dy * size.height),
          size.width * 0.045 * twinkle,
          _glitter[(i ~/ 2) % _glitter.length].withValues(alpha: twinkle),
        );
      }
    }

    // Halo: a golden shimmer sweeps across the ink, sparkles at stroke ends.
    if (effects.contains(UpgradeEffect.halo)) {
      final band = t * 2.4 - 0.7;
      final shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [
          Colors.transparent,
          AppPalette.rarityLegend,
          Colors.white,
          AppPalette.rarityLegend,
          Colors.transparent,
        ],
        stops: [band - 0.15, band - 0.05, band, band + 0.05, band + 0.15].map((s) => s.clamp(0.0, 1.0)).toList(),
      ).createShader(Offset.zero & size);
      for (final (i, mark) in marks.indexed) {
        _draw(canvas, paths[i], mark, size, widthFactor: 1.8, shader: shader);
      }
      for (final (i, end) in samples.ends.indexed) {
        final phase = (t * 2 + _hash(i + 7)) % 1.0;
        final twinkle = sin(phase * pi);
        _sparkle(
          canvas,
          Offset(end.dx * size.width, end.dy * size.height),
          size.width * 0.035 * twinkle,
          Colors.white.withValues(alpha: twinkle),
        );
      }
    }
    canvas.restore();
  }

  void _paintFire(Canvas canvas, Size size, double t, {required bool strong}) {
    final points = samples.points;
    final perPoint = strong ? 3 : 2;
    for (var i = 0; i < points.length; i++) {
      for (var k = 0; k < perPoint; k++) {
        final phase = (t * (1.8 + k * 0.6) + _hash(i * 5 + k)) % 1.0;
        final base = Offset(points[i].dx * size.width, points[i].dy * size.height);
        final rise = phase * size.height * (strong ? 0.22 : 0.15);
        final sway = sin(phase * 8 + i + k) * size.width * 0.018;
        final height = size.width * (strong ? 0.09 : 0.065) * (1 - phase * 0.7);
        final tip = base + Offset(sway, -rise);
        final color = Color.lerp(
          AppPalette.elementFireCore,
          AppPalette.elementFire,
          phase * 1.4 > 1 ? 1 : phase * 1.4,
        )!.withValues(alpha: 0.85 * (1 - phase));
        _flame(canvas, tip, height, color);
      }
    }
  }

  /// A teardrop flame with its point upwards and a bright core.
  void _flame(Canvas canvas, Offset bottom, double height, Color color) {
    final w = height * 0.42;
    final path = Path()
      ..moveTo(bottom.dx, bottom.dy - height)
      ..quadraticBezierTo(bottom.dx + w * 1.2, bottom.dy - height * 0.35, bottom.dx, bottom.dy)
      ..quadraticBezierTo(bottom.dx - w * 1.2, bottom.dy - height * 0.35, bottom.dx, bottom.dy - height)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawCircle(
      bottom + Offset(0, -height * 0.28),
      w * 0.45,
      Paint()..color = Colors.white.withValues(alpha: color.a * 0.7),
    );
  }

  void _paintIce(Canvas canvas, Size size, double t, {required bool strong}) {
    final points = samples.points;
    final every = strong ? 2 : 4;
    for (var i = 0; i < points.length; i += every) {
      final phase = (t * 1.2 + _hash(i)) % 1.0;
      final scale = sin(phase * pi);
      final center = Offset(points[i].dx * size.width, points[i].dy * size.height);
      _crystal(canvas, center, size.width * (strong ? 0.05 : 0.035) * scale, phase * pi, AppPalette.elementIce);
    }
    // Snow drifting down over the card.
    final flakes = strong ? 24 : 12;
    for (var i = 0; i < flakes; i++) {
      final phase = (t + _hash(i + 100)) % 1.0;
      final x = (_hash(i + 200) + sin(phase * 4 + i) * 0.03) * size.width;
      canvas.drawCircle(
        Offset(x, phase * size.height),
        size.width * 0.008,
        Paint()..color = Colors.white.withValues(alpha: 0.9 * sin(phase * pi)),
      );
    }
  }

  void _paintStorm(Canvas canvas, Size size, double t, {required bool strong}) {
    final points = samples.points;
    if (points.length < 2) return;
    // Lightning jumps between nearby points of the drawing, a few times a second.
    final step = (t * 14).floor();
    final rng = Random(step);
    final bolts = strong ? 7 : 4;
    for (var b = 0; b < bolts; b++) {
      final from = points[rng.nextInt(points.length)];
      final to = points[rng.nextInt(points.length)];
      if ((from - to).distance > 0.6) continue;
      final a = Offset(from.dx * size.width, from.dy * size.height);
      final z = Offset(to.dx * size.width, to.dy * size.height);
      final bolt = Path()..moveTo(a.dx, a.dy);
      const segments = 6;
      for (var s = 1; s < segments; s++) {
        final p = Offset.lerp(a, z, s / segments)!;
        bolt.lineTo(
          p.dx + (rng.nextDouble() - 0.5) * size.width * 0.06,
          p.dy + (rng.nextDouble() - 0.5) * size.width * 0.06,
        );
      }
      bolt.lineTo(z.dx, z.dy);
      canvas.drawPath(
        bolt,
        Paint()
          ..color = AppPalette.elementStorm
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.035
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawPath(
        bolt,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.width * 0.01,
      );
    }
    // Static crackling on the strokes.
    for (var i = 0; i < points.length; i += strong ? 2 : 4) {
      if (rng.nextDouble() > 0.4) continue;
      final c = Offset(points[i].dx * size.width, points[i].dy * size.height);
      canvas.drawCircle(c, size.width * 0.012, Paint()..color = AppPalette.elementStorm.withValues(alpha: 0.9));
    }
  }

  void _sparkle(Canvas canvas, Offset center, double radius, Color color) {
    if (radius <= 0) return;
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final angle = i * pi / 4;
      final r = i.isEven ? radius : radius * 0.25;
      final p = center + Offset(cos(angle), sin(angle)) * r;
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  void _crystal(Canvas canvas, Offset center, double radius, double rotation, Color color) {
    if (radius <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = max(1, radius * 0.18)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final angle = rotation + i * pi / 3;
      final dir = Offset(cos(angle), sin(angle));
      canvas.drawLine(center, center + dir * radius, paint);
      final branch = center + dir * radius * 0.55;
      canvas.drawLine(branch, branch + Offset(cos(angle + 0.7), sin(angle + 0.7)) * radius * 0.3, paint);
      canvas.drawLine(branch, branch + Offset(cos(angle - 0.7), sin(angle - 0.7)) * radius * 0.3, paint);
    }
  }

  @override
  bool shouldRepaint(_EffectPainter oldDelegate) =>
      oldDelegate.sketch != sketch ||
      oldDelegate.element != element ||
      oldDelegate.accent != accent ||
      !setEquals(oldDelegate.effects, effects) ||
      oldDelegate.animation != animation ||
      oldDelegate.layers != layers;
}
