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
/// While they animate, the layers that keep their shape (the drawing, its
/// ink shadow, outline, afterimages, light and element glow) are drawn once
/// per size into images, so a frame only moves and fades them instead of
/// drawing and blurring every stroke again; the flames, crystals and
/// sparkles are small pictures drawn all at once. A still frame is drawn
/// once into an image, shared by every view showing it.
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
  final _layers = _Layers();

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
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    if (animated) _layers.devicePixelRatio = ratio;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _EffectPainter(
          animation: animated || widget.animate
              ? _controller
              : const AlwaysStoppedAnimation(EffectSketchView.stillFrame),
          sketch: widget.sketch,
          samples: _samples,
          layers: animated ? _layers : null,
          // A still frame comes from an image, drawn once and shared by
          // every view showing it: in a grid, it costs no more each frame
          // than a plain picture.
          stillRatio: widget.animate ? null : ratio,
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

/// Still frames of [EffectSketchView]s, as images: the most recently shown
/// ones are kept, so scrolling back through a grid doesn't draw them again.
abstract final class _StillFrames {
  /// About two screens of a hero grid.
  static const _kept = 48;
  static final _images = <Object, ui.Image>{};

  static ui.Image image(Object key, Size size, double ratio, void Function(Canvas canvas) draw) {
    final image = _images.remove(key) ?? _Layers.rasterize(size, ratio, draw);
    // Most recently used last.
    _images[key] = image;
    while (_images.length > _kept) {
      final oldest = _images.keys.first;
      _images.remove(oldest)!.dispose();
    }
    return image;
  }
}

/// The layers of an [EffectSketchView] that keep their shape, each drawn
/// once into an image at its size, then drawn moved and faded every frame.
enum _Layer { shadow, echo, light, outline, glow, drawing, ember, emberCore, stormCore, iceCore, haloMask }

class _Layers {
  final _images = <_Layer, ui.Image>{};
  Size? _size;
  double _devicePixelRatio = 1;

  set devicePixelRatio(double value) {
    if (value == _devicePixelRatio) return;
    clear();
    _devicePixelRatio = value;
  }

  static const _maxPixels = 2048;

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

  ui.Image _rasterize(Size size, void Function(Canvas canvas) draw) =>
      // A layer, even a large card's, needs no more than this many pixels across.
      rasterize(size, min(_devicePixelRatio, _maxPixels / (max(size.width, size.height) + 2 * _margin(size))), draw);

  /// [draw]n on a card of [size] with room around it, into an image at
  /// [ratio] pixels per logical pixel.
  static ui.Image rasterize(Size size, double ratio, void Function(Canvas canvas) draw) {
    final margin = _margin(size);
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
  void paint(Canvas canvas, ui.Image image, Size size, {Offset offset = Offset.zero, double opacity = 1}) =>
      drawImage(canvas, image, size, offset: offset, opacity: opacity);

  /// Draws an image made by [rasterize] over a card of [size].
  static void drawImage(Canvas canvas, ui.Image image, Size size, {Offset offset = Offset.zero, double opacity = 1}) {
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
    this.stillRatio,
    required this.effects,
    required this.element,
    required this.accent,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Sketch sketch;
  final _StrokeSamples samples;

  /// The images of the layers that keep their shape, or null to draw the
  /// strokes straight onto the canvas.
  final _Layers? layers;

  /// The device pixel ratio to draw a still frame's image at, or null to
  /// paint the frame straight onto the canvas.
  final double? stillRatio;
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
    final ratio = stillRatio;
    if (ratio == null || size.isEmpty || !size.isFinite) return _paintFrame(canvas, size);
    // A sketch is equal only to itself: a new drawing is a new sketch.
    final effectsKey = ([...effects.map((e) => e.index)]..sort()).join(',');
    final image = _StillFrames.image(
      (sketch, effectsKey, element, accent, size, ratio),
      size,
      ratio,
      (canvas) => _paintFrame(canvas, size),
    );
    _Layers.drawImage(canvas, image, size);
  }

  void _paintFrame(Canvas canvas, Size size) {
    final t = animation.value;
    final marks = samples.marks;
    final paths = samples.paths(size, (mark) => _markPath(mark, size));
    final pulse = 0.65 + 0.35 * sin(t * 2 * pi);
    final layers = size.isEmpty || !size.isFinite ? null : this.layers;

    // Every mark in [color] (its own if null), [widthFactor] times as wide.
    void Function(Canvas canvas, double opacity) marksIn(Color? color, {double widthFactor = 1, double blur = 0}) =>
        (canvas, opacity) {
          for (final (i, mark) in marks.indexed) {
            final c = color ?? mark.color;
            _draw(
              canvas,
              paths[i],
              mark,
              size,
              color: c.withValues(alpha: c.a * opacity),
              widthFactor: widthFactor,
              blur: blur,
            );
          }
        };

    // Draws a layer, moved by [offset], [opacity] times as opaque: from the
    // [kind] layer's image while animating, else straight onto the canvas.
    void layer(
      _Layer kind,
      void Function(Canvas canvas, double opacity) draw, {
      Offset offset = Offset.zero,
      double opacity = 1,
    }) {
      if (layers == null) {
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
        draw(canvas, opacity);
        canvas.restore();
      } else {
        final image = layers.image(kind, size, (canvas) => draw(canvas, 1));
        layers.paint(canvas, image, size, offset: offset, opacity: opacity);
      }
    }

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

    // Shadow: the ink casts a soft shadow onto the cardboard.
    if (effects.contains(UpgradeEffect.shadow)) {
      layer(
        _Layer.shadow,
        marksIn(Colors.black.withValues(alpha: 0.35), widthFactor: 1.6, blur: 3),
        offset: Offset(size.width * 0.025, size.width * 0.035),
      );
    }

    // Echo: two glowing afterimages circle the drawing.
    if (effects.contains(UpgradeEffect.echo)) {
      for (var k = 0; k < 2; k++) {
        final angle = (t + k / 2) * 2 * pi;
        layer(
          _Layer.echo,
          marksIn(_glow.withValues(alpha: 0.45), widthFactor: 1.6, blur: 1.5),
          offset: Offset(cos(angle) * size.width * 0.045, sin(angle) * size.width * 0.03),
        );
      }
    }

    // Light: the strokes glow from behind.
    if (effects.contains(UpgradeEffect.light)) {
      layer(_Layer.light, marksIn(_glow.withValues(alpha: 0.55), widthFactor: 5, blur: 6), opacity: pulse);
    }

    // Outline: a sticker edge, white inside a rim of the accent colour.
    if (effects.contains(UpgradeEffect.outline)) {
      layer(_Layer.outline, (canvas, opacity) {
        marksIn(_glow, widthFactor: 4)(canvas, opacity);
        marksIn(Colors.white, widthFactor: 2.8)(canvas, opacity);
      });
    }

    // Element: the ink itself burns, freezes or crackles.
    final hasElement = effects.contains(UpgradeEffect.element) && element != null;
    final storming = hasElement && element == ElementKind.storm && (t * 14).floor().isEven;
    if (hasElement) {
      final strength = effects.contains(UpgradeEffect.aura) ? 1.0 : 0.75;
      // At its brightest while storming, dimmer and pulsing otherwise.
      layer(
        _Layer.glow,
        marksIn(_glow.withValues(alpha: 0.95 * strength), widthFactor: 3.2, blur: 3),
        opacity: storming ? 1 : 0.7 * pulse / 0.95,
      );
    }

    // The drawing itself.
    layer(_Layer.drawing, marksIn(null));
    if (hasElement && element == ElementKind.fire) {
      // A flickering ember core inside every line.
      if (layers == null) {
        for (final (i, mark) in marks.indexed) {
          final flicker = 0.5 + 0.5 * sin(t * 2 * pi * 3 + i);
          final color = Color.lerp(AppPalette.elementFire, AppPalette.elementFireCore, flicker)!;
          _draw(canvas, paths[i], mark, size, color: color, widthFactor: 0.45);
        }
      } else {
        // Animated, all lines flicker together, from two images.
        layer(_Layer.ember, marksIn(AppPalette.elementFire, widthFactor: 0.45));
        layer(
          _Layer.emberCore,
          marksIn(AppPalette.elementFireCore, widthFactor: 0.45),
          opacity: 0.5 + 0.5 * sin(t * 2 * pi * 3),
        );
      }
    }
    if (storming) layer(_Layer.stormCore, marksIn(Colors.white.withValues(alpha: 0.85), widthFactor: 0.4));
    if (element == ElementKind.ice && hasElement) {
      layer(_Layer.iceCore, marksIn(Colors.white.withValues(alpha: 0.7), widthFactor: 0.35));
    }

    // Aura: pulses of energy run along every stroke and outline.
    if (effects.contains(UpgradeEffect.aura)) {
      final metrics = samples.metrics;
      for (final (i, mark) in marks.indexed) {
        for (final metric in metrics[i]) {
          final length = metric.length;
          final start = ((t * 1.5 + _hash(i)) % 1.0) * length;
          final segment = metric.extractPath(start, min(length, start + max(12, length * 0.25)));
          if (layers == null) {
            canvas.drawPath(segment, _linePaint(mark, size, color: _glow, factor: 3, blur: 4));
          } else {
            // Animated, a soft edge of wider, fainter lines instead of a blur.
            for (final (factor, alpha) in const [(4.4, 0.16), (3.5, 0.28), (2.6, 0.6)]) {
              canvas.drawPath(
                segment,
                _linePaint(
                  mark,
                  size,
                  color: _glow.withValues(alpha: alpha),
                  factor: factor,
                ),
              );
            }
          }
          canvas.drawPath(segment, _linePaint(mark, size, color: Colors.white, factor: 1.2));
        }
      }
    }

    if (effects.contains(UpgradeEffect.element) && element != null) {
      final strong = effects.contains(UpgradeEffect.aura);
      switch (element!) {
        case ElementKind.fire:
          _paintFire(canvas, size, t, strong: strong);
        case ElementKind.ice:
          _paintIce(canvas, size, t, strong: strong);
        case ElementKind.storm:
          _paintStorm(canvas, size, t, strong: strong);
      }
    }

    // Glitter: sparkles twinkle up and down the lines.
    if (effects.contains(UpgradeEffect.glitter)) {
      final sparkles = _Sprites();
      final points = samples.points;
      for (var i = 0; i < points.length; i += 2) {
        final phase = (t * 1.6 + _hash(i + 31)) % 1.0;
        final twinkle = max(0.0, sin(phase * 2 * pi));
        sparkles.add(
          _Sprite.sparkle,
          Offset(points[i].dx * size.width, points[i].dy * size.height),
          size.width * 0.045 * twinkle,
          _glitter[(i ~/ 2) % _glitter.length].withValues(alpha: twinkle),
        );
      }
      sparkles.paint(canvas);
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
      if (layers == null) {
        for (final (i, mark) in marks.indexed) {
          _draw(canvas, paths[i], mark, size, widthFactor: 1.8, shader: shader);
        }
      } else if (band > -0.15 && band < 1.15) {
        // The ink's shape from its image, coloured by the shimmer.
        final bounds = (Offset.zero & size).inflate(_Layers._margin(size));
        canvas.saveLayer(bounds, Paint());
        layer(_Layer.haloMask, marksIn(Colors.white, widthFactor: 1.8));
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = shader
            ..blendMode = BlendMode.srcIn,
        );
        canvas.restore();
      }
      final sparkles = _Sprites();
      for (final (i, end) in samples.ends.indexed) {
        final phase = (t * 2 + _hash(i + 7)) % 1.0;
        final twinkle = sin(phase * pi);
        sparkles.add(
          _Sprite.sparkle,
          Offset(end.dx * size.width, end.dy * size.height),
          size.width * 0.035 * twinkle,
          Colors.white.withValues(alpha: twinkle),
        );
      }
      sparkles.paint(canvas);
    }
    canvas.restore();
  }

  void _paintFire(Canvas canvas, Size size, double t, {required bool strong}) {
    final points = samples.points;
    final perPoint = strong ? 3 : 2;
    final flames = _Sprites();
    final cores = _Sprites();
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
        // A teardrop flame with its point upwards and a bright core.
        flames.add(_Sprite.flame, tip, height, color);
        cores.add(
          _Sprite.disc,
          tip + Offset(0, -height * 0.28),
          height * 0.42 * 0.45,
          Colors.white.withValues(alpha: color.a * 0.7),
        );
      }
    }
    flames.paint(canvas);
    cores.paint(canvas);
  }

  void _paintIce(Canvas canvas, Size size, double t, {required bool strong}) {
    final points = samples.points;
    final every = strong ? 2 : 4;
    final crystals = _Sprites();
    for (var i = 0; i < points.length; i += every) {
      final phase = (t * 1.2 + _hash(i)) % 1.0;
      final scale = sin(phase * pi);
      final center = Offset(points[i].dx * size.width, points[i].dy * size.height);
      crystals.add(
        _Sprite.crystal,
        center,
        size.width * (strong ? 0.05 : 0.035) * scale,
        AppPalette.elementIce,
        rotation: phase * pi,
      );
    }
    crystals.paint(canvas);
    // Snow drifting down over the card.
    final snow = _Sprites();
    final flakes = strong ? 24 : 12;
    for (var i = 0; i < flakes; i++) {
      final phase = (t + _hash(i + 100)) % 1.0;
      final x = (_hash(i + 200) + sin(phase * 4 + i) * 0.03) * size.width;
      snow.add(
        _Sprite.disc,
        Offset(x, phase * size.height),
        size.width * 0.008,
        Colors.white.withValues(alpha: 0.9 * sin(phase * pi)),
      );
    }
    snow.paint(canvas);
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
    final sparks = _Sprites();
    for (var i = 0; i < points.length; i += strong ? 2 : 4) {
      if (rng.nextDouble() > 0.4) continue;
      final c = Offset(points[i].dx * size.width, points[i].dy * size.height);
      sparks.add(_Sprite.disc, c, size.width * 0.012, AppPalette.elementStorm.withValues(alpha: 0.9));
    }
    sparks.paint(canvas);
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

/// The small shapes effects scatter over a card: flames, discs, ice
/// crystals and sparkles.
enum _Sprite {
  /// A teardrop flame, its point upwards, sized by its height, placed by
  /// the middle of its bottom.
  flame,

  /// A round dot, sized and placed by its radius and centre.
  disc,

  /// A six-armed ice crystal, sized by its radius.
  crystal,

  /// An eight-pointed star, sized by its radius.
  sparkle;

  /// Each sprite's square in the atlas, in pixels.
  static const cell = 64.0;
  static const _flameHeight = 44.0;
  static const _radius = 28.0;

  Rect get rect => Rect.fromLTWH(index * cell, 0, cell, cell);

  /// The point placed where it's drawn, within its square.
  Offset get anchor => this == flame ? const Offset(cell / 2, cell - 6) : const Offset(cell / 2, cell / 2);

  /// The size the sprite is drawn at in the atlas: a flame's height,
  /// otherwise its radius.
  double get size => this == flame ? _flameHeight : _radius;

  /// All the sprites in white, side by side, drawn once.
  static final ui.Image atlas = () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final white = Paint()..color = Colors.white;
    for (final sprite in values) {
      final a = sprite.rect.topLeft + sprite.anchor;
      switch (sprite) {
        case flame:
          const h = _flameHeight;
          const w = h * 0.42;
          canvas.drawPath(
            Path()
              ..moveTo(a.dx, a.dy - h)
              ..quadraticBezierTo(a.dx + w * 1.2, a.dy - h * 0.35, a.dx, a.dy)
              ..quadraticBezierTo(a.dx - w * 1.2, a.dy - h * 0.35, a.dx, a.dy - h)
              ..close(),
            Paint()
              ..color = Colors.white
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
          );
        case disc:
          canvas.drawCircle(a, _radius, white);
        case crystal:
          final paint = Paint()
            ..color = Colors.white
            ..strokeWidth = _radius * 0.18
            ..strokeCap = StrokeCap.round;
          for (var i = 0; i < 6; i++) {
            final angle = i * pi / 3;
            final dir = Offset(cos(angle), sin(angle));
            canvas.drawLine(a, a + dir * _radius, paint);
            final branch = a + dir * _radius * 0.55;
            canvas.drawLine(branch, branch + Offset(cos(angle + 0.7), sin(angle + 0.7)) * _radius * 0.3, paint);
            canvas.drawLine(branch, branch + Offset(cos(angle - 0.7), sin(angle - 0.7)) * _radius * 0.3, paint);
          }
        case sparkle:
          final path = Path();
          for (var i = 0; i < 8; i++) {
            final angle = i * pi / 4;
            final p = a + Offset(cos(angle), sin(angle)) * (i.isEven ? _radius : _radius * 0.25);
            i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
          }
          canvas.drawPath(path..close(), white);
      }
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync((cell * values.length).toInt(), cell.toInt());
    } finally {
      picture.dispose();
    }
  }();
}

/// Sprites to draw in one go, each scaled, turned and tinted.
class _Sprites {
  final _transforms = <RSTransform>[];
  final _rects = <Rect>[];
  final _colors = <Color>[];

  /// Adds [sprite] at [at], [size] large (see [_Sprite.size]), in [color].
  void add(_Sprite sprite, Offset at, double size, Color color, {double rotation = 0}) {
    if (size <= 0 || color.a <= 0) return;
    _transforms.add(
      RSTransform.fromComponents(
        rotation: rotation,
        scale: size / sprite.size,
        anchorX: sprite.anchor.dx,
        anchorY: sprite.anchor.dy,
        translateX: at.dx,
        translateY: at.dy,
      ),
    );
    _rects.add(sprite.rect);
    _colors.add(color);
  }

  void paint(Canvas canvas) {
    if (_transforms.isEmpty) return;
    canvas.drawAtlas(
      _Sprite.atlas,
      _transforms,
      _rects,
      _colors,
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
}
