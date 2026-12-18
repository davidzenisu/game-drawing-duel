import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../theme/palette.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/upgrades.dart';
import 'sketch_canvas.dart';
import 'stroke_effects.dart';

export 'stroke_effects.dart' show elementColor;

/// A white cardboard card that holds a drawing.
class CardboardCard extends StatelessWidget {
  const CardboardCard({super.key, required this.child, this.shadow = false});

  final Widget child;
  final bool shadow;

  /// The card's padding around its drawing.
  static const padding = 4.0;

  /// The card itself, with a big [shadow] for the ink shadow upgrade.
  static BoxDecoration decoration({bool shadow = false}) => BoxDecoration(
    color: AppPalette.cardboard,
    borderRadius: BorderRadius.circular(4),
    border: Border.all(color: AppPalette.cardboardEdge, width: 1.5),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.18),
        blurRadius: 4,
        offset: const Offset(0, 2),
      ),
      if (shadow)
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.55),
          blurRadius: 18,
          offset: const Offset(10, 14),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: cardAspectRatio,
      child: DecoratedBox(
        decoration: decoration(shadow: shadow),
        child: Padding(padding: const EdgeInsets.all(padding), child: child),
      ),
    );
  }
}

/// A character slotted into a plastic standee base, decorated with the
/// effects unlocked through duplicates.
class Standee extends StatelessWidget {
  const Standee({
    super.key,
    required this.card,
    this.width = 140,
    this.effects = const [],
    this.element,
    this.hidden = false,
    this.still = false,
  });

  final CharacterCard card;
  final double width;
  final List<UpgradeEffect> effects;
  final ElementKind? element;

  /// Shows the [effects] as one still frame instead of animating them: for
  /// grids and lists, where many cards show at once.
  final bool still;

  /// Shows a question mark instead of the drawing, for a character you
  /// don't own yet.
  final bool hidden;

  /// The colour its effects glow in without an element: the basics' grey
  /// would hardly glow.
  Color get _accent => card.rarity == Rarity.basic ? AppPalette.brushBlue : card.rarity.color;

  double get _cardHeight => width / cardAspectRatio;
  double get _baseWidth => width * 0.62;

  /// How tall it stands, card and base.
  double get height => _cardHeight + StandeeBase.heightFor(_baseWidth);

  @override
  Widget build(BuildContext context) {
    if (still && !hidden) return _StillStandee(standee: this);
    return _live(effects);
  }

  /// The standee as widgets, with [effects].
  Widget _live(List<UpgradeEffect> effects) {
    final cardHeight = _cardHeight;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: width,
            height: cardHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: CardboardCard(
                    shadow: effects.contains(UpgradeEffect.shadow),
                    child: hidden
                        ? Center(
                            child: Icon(
                              Icons.question_mark_rounded,
                              size: width * 0.45,
                              color: AppPalette.plasticShade,
                            ),
                          )
                        : effects.isEmpty
                        ? SketchView(card.sketch)
                        : EffectSketchView(
                            sketch: card.sketch,
                            effects: effects,
                            element: element,
                            animate: !still,
                            accent: _accent,
                          ),
                  ),
                ),
                if (effects.contains(UpgradeEffect.halo))
                  Positioned.fromRect(rect: _Halo.rect(width), child: const _Halo()),
              ],
            ),
          ),
          StandeeBase(width: _baseWidth),
        ],
      ),
    );
  }

  /// Paints it onto [canvas] the way [build] shows it, its effects still.
  void _paint(Canvas canvas) {
    final cardHeight = _cardHeight;
    final cardSize = Size(width, cardHeight);
    CardboardCard.decoration(
      shadow: effects.contains(UpgradeEffect.shadow),
    ).createBoxPainter().paint(canvas, Offset.zero, ImageConfiguration(size: cardSize));
    const padding = CardboardCard.padding;
    final inner = Size(width - 2 * padding, cardHeight - 2 * padding);
    canvas
      ..save()
      ..translate(padding, padding);
    if (effects.isEmpty) {
      SketchPainter(card.sketch.marks).paint(canvas, inner);
    } else {
      paintStillEffects(
        canvas,
        inner,
        sketch: card.sketch,
        effects: effects,
        element: element,
        accent: _accent,
      );
    }
    canvas.restore();
    if (effects.contains(UpgradeEffect.halo)) {
      final halo = _Halo.rect(width);
      _Halo.decoration
          .createBoxPainter(_noChange)
          .paint(canvas, halo.topLeft, ImageConfiguration(size: halo.size));
    }
    final base = _baseWidth;
    canvas
      ..save()
      ..translate((width - base) / 2, cardHeight);
    _BasePainter().paint(canvas, Size(base, StandeeBase.heightFor(base)));
    canvas.restore();
  }
}

/// Decorations painted into a picture have no images to wait for.
void _noChange() {}

/// A [Standee] with [Standee.still] effects, shown as one picture: a frame
/// of scrolling or of a tap in a grid then only draws an image per card,
/// not its shadows, glows and strokes again. Until its picture is made,
/// between frames, it shows the card without its effects.
class _StillStandee extends StatefulWidget {
  const _StillStandee({required this.standee});

  final Standee standee;

  @override
  State<_StillStandee> createState() => _StillStandeeState();
}

class _StillStandeeState extends State<_StillStandee> {
  ui.Image? _image;
  Object? _key;

  /// Its request for a picture, while it waits for one.
  VoidCallback? _waiting;

  void _stopWaiting() {
    if (_waiting case final waiting?) _StandeePictures.cancel(_key!, waiting);
    _waiting = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final standee = widget.standee;
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    // A sketch is equal only to itself: a new drawing is a new sketch.
    final key = (
      standee.card.sketch,
      standee.effects.map((e) => e.index).join(','),
      standee.element,
      standee.card.rarity,
      standee.width,
      ratio,
    );
    if (key != _key) {
      _stopWaiting();
      _key = key;
      _image?.dispose();
      _image = _StandeePictures.cached(key);
      if (_image == null) {
        void ready() {
          _waiting = null;
          setState(() => _image = _StandeePictures.cached(key));
        }

        _waiting = ready;
        _StandeePictures.request(key, () => _StandeePictures.draw(standee, ratio), ready);
      }
    }
    final image = _image;
    if (image == null) {
      return standee._live(const []);
    }
    return CustomPaint(
      size: Size(standee.width, standee.height),
      painter: _PicturePainter(image, _StandeePictures.margin(standee.width)),
    );
  }
}

class _PicturePainter extends CustomPainter {
  _PicturePainter(this.image, this.margin);

  final ui.Image image;
  final double margin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      (Offset.zero & size).inflate(margin),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.margin != margin;
}

/// The pictures of still standees, made between frames and kept while they
/// fit, the ones shown last kept longest.
abstract final class _StandeePictures {
  /// About fifty grid cards on a phone.
  static const _maxBytes = 64 << 20;
  static final _images = <Object, ui.Image>{};
  static var _bytes = 0;
  static final _waiting = <Object, ({ui.Image Function() make, List<VoidCallback> ready})>{};

  /// Room around a standee [width] wide for its shadows and glows.
  static double margin(double width) => 12 + width * 0.32;

  /// The picture for [key], its own handle to dispose, or null if not made yet.
  static ui.Image? cached(Object key) {
    final image = _images.remove(key);
    if (image == null) return null;
    _images[key] = image;
    return image.clone();
  }

  /// Makes the picture for [key] with [make] between frames, then calls
  /// [ready].
  static void request(Object key, ui.Image Function() make, VoidCallback ready) {
    final waiting = _waiting[key];
    if (waiting != null) return waiting.ready.add(ready);
    _waiting[key] = (make: make, ready: [ready]);
    _timer ??= Timer(_wait, _make);
  }

  /// Withdraws the request [ready] made for [key]: its picture is made only
  /// while some view still waits for it.
  static void cancel(Object key, VoidCallback ready) {
    final waiting = _waiting[key];
    if (waiting == null) return;
    waiting.ready.remove(ready);
    if (waiting.ready.isEmpty) _waiting.remove(key);
    if (_waiting.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }

  static Timer? _timer;

  /// About a frame.
  static const _wait = Duration(milliseconds: 16);

  /// How long to make pictures for at a time, between two frames.
  static const _budget = Duration(milliseconds: 8);

  /// How many times to wait for a quiet moment (about a quarter second)
  /// before making one picture anyway, so something that never stops
  /// animating doesn't keep cards plain.
  static const _patience = 15;

  static var _deferred = 0;

  /// Makes waiting pictures for a while, once nothing animates or scrolls
  /// by itself, so they don't slow its frames down.
  static void _make() {
    _timer = null;
    final busy = SchedulerBinding.instance.transientCallbackCount > 0;
    if (busy && _deferred < _patience) {
      _deferred++;
      _timer = Timer(_wait, _make);
      return;
    }
    _deferred = 0;
    final started = Stopwatch()..start();
    var made = 0;
    while (_waiting.isNotEmpty && (started.elapsed < _budget) && !(busy && made > 0)) {
      made++;
      final key = _waiting.keys.first;
      final waiting = _waiting.remove(key)!;
      if (!_images.containsKey(key)) {
        final image = waiting.make();
        _images[key] = image;
        _bytes += image.width * image.height * 4;
        while (_bytes > _maxBytes && _images.length > 1) {
          final dropped = _images.remove(_images.keys.first)!;
          _bytes -= dropped.width * dropped.height * 4;
          dropped.dispose();
        }
      }
      for (final ready in waiting.ready) {
        ready();
      }
    }
    if (_waiting.isNotEmpty) _timer = Timer(_wait, _make);
  }

  static ui.Image draw(Standee standee, double ratio) {
    final margin = _StandeePictures.margin(standee.width);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(ratio)
      ..translate(margin, margin);
    standee._paint(canvas);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(
        ((standee.width + 2 * margin) * ratio).ceil(),
        ((standee.height + 2 * margin) * ratio).ceil(),
      );
    } finally {
      picture.dispose();
    }
  }
}

class StandeeBase extends StatelessWidget {
  const StandeeBase({super.key, required this.width});

  final double width;

  /// How tall a base [width] wide is.
  static double heightFor(double width) => width * 0.32;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(width, heightFor(width)), painter: _BasePainter());
  }
}

class _BasePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final slot = Rect.fromLTWH(size.width * 0.1, 0, size.width * 0.8, size.height * 0.35);
    final disc = Rect.fromLTWH(0, size.height * 0.2, size.width, size.height * 0.8);
    canvas.drawOval(
      disc.shift(const Offset(0, 3)),
      Paint()..color = Colors.black.withValues(alpha: 0.25),
    );
    canvas.drawOval(disc, Paint()..color = AppPalette.plasticShade);
    canvas.drawOval(
      Rect.fromLTWH(disc.left, disc.top, disc.width, disc.height * 0.8),
      Paint()..color = AppPalette.plastic,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(slot, const Radius.circular(3)),
      Paint()..color = AppPalette.plasticShade,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(slot.deflate(2), const Radius.circular(2)),
      Paint()..color = AppPalette.plastic,
    );
    canvas.drawArc(
      Rect.fromLTWH(
        disc.left + size.width * 0.12,
        disc.top + 2,
        disc.width * 0.5,
        disc.height * 0.5,
      ),
      pi * 1.05,
      pi * 0.5,
      false,
      Paint()
        ..color = AppPalette.plasticHighlight
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BasePainter oldDelegate) => false;
}

class _Halo extends StatelessWidget {
  const _Halo();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(decoration: decoration);
  }

  static final decoration = ShapeDecoration(
    shape: const OvalBorder(side: BorderSide(color: AppPalette.rarityLegend, width: 4)),
    shadows: [BoxShadow(color: AppPalette.rarityLegend.withValues(alpha: 0.8), blurRadius: 12)],
  );

  /// Where the halo hovers over a standee [width] wide.
  static Rect rect(double width) =>
      Rect.fromLTWH(width * 0.2, -width * 0.16, width * 0.6, width * 0.14);
}

/// JRPG-style nameplate as seen in `docs/images`.
class Nameplate extends StatelessWidget {
  const Nameplate({
    super.key,
    required this.name,
    required this.title,
    this.rarity,
    this.compact = false,
    this.nameFirst = false,
    this.large = false,
    this.enemyStars,
    this.titleLines = 3,
  });

  final String name;
  final String title;
  final Rarity? rarity;
  final bool compact;

  /// Shows the name above the title, as on a challenger's nameplate.
  final bool nameFirst;

  /// Extra large text for the challenger in a fight.
  final bool large;

  /// A challenger's stars when they're known (a campaign fight), shown
  /// instead of its [rarity], on as many rows as they take: its own in
  /// purple, its boost stars in yellow and its Arena stars in red.
  final ChallengerStars? enemyStars;

  /// The most lines a [nameFirst] nameplate's title takes before it's cut
  /// off with an ellipsis.
  final int titleLines;

  /// How many lines of title fit a challenger's [nameFirst], non-compact
  /// nameplate (with its rarity stars) when it may be [maxHeight] high: at
  /// least 3, the most it takes where the height isn't known.
  static int titleLinesToFit(
    BuildContext context, {
    required double maxHeight,
    bool large = false,
  }) {
    const fewest = 3;
    if (!maxHeight.isFinite) return fewest;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double lineHeight(TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: 'Ag', style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final height = painter.height;
      painter.dispose();
      return height;
    }

    // Padding, border and the star row, as laid out in [build].
    const chrome = 2 * 10 + 2 * 3 + 16;
    final room =
        maxHeight - chrome - lineHeight(_nameStyle(textTheme, compact: false, large: large));
    return max(
      fewest,
      (room / lineHeight(_titleStyle(textTheme, compact: false, large: large))).floor(),
    );
  }

  static TextStyle _titleStyle(TextTheme textTheme, {required bool compact, required bool large}) =>
      (compact
              ? textTheme.labelSmall
              : large
              ? textTheme.titleLarge
              : textTheme.titleSmall)!
          .copyWith(
            color: AppPalette.nameplateText,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          );

  static TextStyle _nameStyle(TextTheme textTheme, {required bool compact, required bool large}) =>
      (compact
              ? textTheme.titleMedium
              : large
              ? textTheme.displaySmall
              : textTheme.headlineSmall)!
          .copyWith(
            color: AppPalette.nameplateText,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w900,
            letterSpacing: 1.5,
          );

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final titleStyle = _titleStyle(textTheme, compact: compact, large: large);
    final nameStyle = _nameStyle(textTheme, compact: compact, large: large);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppPalette.nameplateTop, AppPalette.nameplateBottom],
        ),
        borderRadius: BorderRadius.circular(compact ? 10 : 16),
        border: Border.all(color: AppPalette.nameplateBorder, width: compact ? 2 : 3),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 14, vertical: compact ? 6 : 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (enemyStars case final stars?)
              Wrap(
                children: [
                  for (final (count, color) in [
                    (stars.own, AppPalette.enemyOwnStar),
                    (stars.boost, AppPalette.enemyBoostStar),
                    (stars.arena, AppPalette.enemyArenaStar),
                  ])
                    for (var i = 0; i < count; i++)
                      Icon(Icons.star_rounded, size: compact ? 13 : 17, color: color),
                ],
              )
            else if (rarity != null)
              StarRow(rarity: rarity!, size: compact ? 12 : 16),
            if (!nameFirst)
              Text(title, style: titleStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (large)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(name, style: nameStyle, maxLines: 1),
              )
            else
              Text(name, style: nameStyle, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (nameFirst)
              Text(title, style: titleStyle, maxLines: titleLines, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.rarity, this.size = 16});

  final Rarity rarity;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rarity.stars; i++)
          Icon(Icons.star_rounded, size: size, color: rarity.color),
      ],
    );
  }
}

/// The back of a character card, used before the reveal. A [glow] around it
/// hints at what's on the other side.
class CardBack extends StatelessWidget {
  const CardBack({super.key, required this.width, this.glow});

  final double width;
  final Color? glow;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: cardAspectRatio,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white, width: max(2, width * 0.02)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppPalette.nameplateTop, AppPalette.nameplateBottom],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
              if (glow != null)
                BoxShadow(color: glow!, blurRadius: width * 0.18, spreadRadius: width * 0.03),
            ],
          ),
          child: Center(
            child: Icon(
              Icons.brush_rounded,
              color: Colors.white.withValues(alpha: 0.85),
              size: width * 0.4,
            ),
          ),
        ),
      ),
    );
  }
}
