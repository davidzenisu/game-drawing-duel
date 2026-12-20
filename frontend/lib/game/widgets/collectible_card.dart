import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import 'sketch_canvas.dart';

/// A collectible card's frame: a card's rarity, or a crowned hero's or
/// setup drawing's (which doesn't trade), by its rarity.
enum CardFrame {
  common(
    gem: AppPalette.cardCommon,
    ink: Color(0xFFF4F6F8),
    foil: 0,
    colors: [Color(0xFF7D8995), Color(0xFF56616C)],
  ),
  silver(
    gem: Color(0xFFDFE6EC),
    ink: Color(0xFF1F2630),
    foil: 0.55,
    colors: [
      Color(0xFFEEF2F6),
      Color(0xFFA6B2BF),
      Color(0xFFF7FAFC),
      Color(0xFF8F9DAB),
      Color(0xFFDFE6EC),
    ],
  ),
  gold(
    gem: AppPalette.cardGold,
    ink: Color(0xFF3A2A05),
    foil: 0.8,
    colors: [
      Color(0xFFFFE08A),
      Color(0xFFC8901A),
      Color(0xFFFFF1B8),
      Color(0xFFB07812),
      Color(0xFFF3C851),
    ],
  ),
  // A crowned hero's or setup drawing's, by its rarity: it doesn't trade.
  basic(
    gem: AppPalette.rarityBasic,
    ink: Color(0xFFF4F6F8),
    foil: 0.25,
    tradeable: false,
    colors: [Color(0xFF9AA5B0), Color(0xFF5F6A75), Color(0xFF8A96A2)],
  ),
  adventurer(
    gem: AppPalette.rarityAdventurer,
    ink: Color(0xFFEFFFF6),
    foil: 0.35,
    tradeable: false,
    colors: [Color(0xFF5FCB98), Color(0xFF1F7A51), Color(0xFF45B07E)],
  ),
  hero(
    gem: AppPalette.rarityHero,
    ink: Color(0xFFF3ECFF),
    foil: 0.45,
    tradeable: false,
    colors: [Color(0xFF9A6CE8), Color(0xFF4A2A8C), Color(0xFF8A5CF0)],
  ),
  legend(
    gem: AppPalette.rarityLegend,
    ink: Color(0xFF3A2A05),
    foil: 0.8,
    tradeable: false,
    colors: [
      Color(0xFFFFF0A0),
      Color(0xFFF2C230),
      Color(0xFFFFF7C8),
      Color(0xFFD9A010),
      Color(0xFFFFE066),
    ],
  );

  const CardFrame({
    required this.gem,
    required this.ink,
    required this.foil,
    required this.colors,
    this.tradeable = true,
  });

  /// The rarity gem's colour, by the name.
  final Color gem;

  /// Text printed straight on the frame.
  final Color ink;

  /// How strongly a foil sheen sweeps across it as it tilts: none for a
  /// common card.
  final double foil;
  final List<Color> colors;

  /// A card's frame, which trades; not a crowned hero's or setup drawing's.
  final bool tradeable;

  static CardFrame of(CardRarity rarity) => switch (rarity) {
    CardRarity.common => common,
    CardRarity.silver => silver,
    CardRarity.gold => gold,
  };

  /// A crowned hero's or setup drawing's frame, by its rarity.
  static CardFrame ofRarity(Rarity rarity) => switch (rarity) {
    Rarity.basic => basic,
    Rarity.adventurer => adventurer,
    Rarity.hero => hero,
    Rarity.legend => legend,
  };

  Gradient get gradient =>
      LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors);
}

/// What a collectible card prints: its drawing, name and title, its type
/// and theme, its stars, its album number, its artist and its week.
class CardFace {
  const CardFace({
    required this.card,
    required this.frame,
    required this.type,
    required this.theme,
    required this.number,
    required this.stars,
    this.starParts,
    this.week,
  });

  /// A Trading Post card, from its challenger's [week] number.
  factory CardFace.ofCard(TradingCard card, {required int week}) => CardFace(
    card: card.card,
    frame: CardFrame.of(card.rarity),
    type: card.role.label,
    theme: card.theme.label,
    number: card.label,
    stars: card.stars,
    starParts: card.starParts,
    week: week,
  );

  /// An album entry you have, a card or not, from its [week] number.
  factory CardFace.ofEntry(AlbumEntry entry, CharacterCard card, {required int week}) {
    final rarity = entry.rarity ?? card.rarity;
    return switch (entry.kind) {
      AlbumKind.card => CardFace(
        card: card,
        frame: CardFrame.of(entry.cardRarity ?? CardRarity.common),
        type: (entry.role ?? CardRole.enemy).label,
        theme: (entry.theme ?? card.scenery).label,
        number: entry.label,
        stars: entry.stars ?? 0,
        starParts: entry.starParts,
        week: week,
      ),
      AlbumKind.hero => CardFace(
        card: card,
        frame: CardFrame.ofRarity(rarity),
        type: rarity.label,
        theme: (entry.theme ?? card.scenery).label,
        number: entry.label,
        stars: rarity.stars,
        week: week,
      ),
      AlbumKind.starter => CardFace(
        card: card,
        frame: CardFrame.ofRarity(rarity),
        type: rarity.label,
        theme: 'Setup drawing',
        number: entry.label,
        stars: rarity.stars,
      ),
    };
  }

  final CharacterCard card;
  final CardFrame frame;

  /// A card's role ("Boss"), a hero's or setup drawing's rarity ("Legend").
  final String type;
  final String theme;

  /// Its album number, like `#1-12`.
  final String number;

  /// Its stars; a card's coloured by where they come from ([starParts]),
  /// a hero's or setup drawing's (its rarity's) plain.
  final int stars;
  final ChallengerStars? starParts;

  /// Its week number; null for a setup drawing.
  final int? week;

  bool get tradeable => frame.tradeable;

  /// Its stars' colours, one each.
  List<Color> get starColors => switch (starParts) {
    final parts? => [
      for (var i = 0; i < parts.own; i++) AppPalette.enemyOwnStar,
      for (var i = 0; i < parts.boost; i++) AppPalette.enemyBoostStar,
      for (var i = 0; i < parts.arena; i++) AppPalette.enemyArenaStar,
    ],
    null => [for (var i = 0; i < stars; i++) AppPalette.star],
  };
}

const _paper = Color(0xFFF4EFE2);
const _paperInk = Color(0xFF1F1B14);
const _paperFaint = Color(0xFF5A5244);

/// A collectible card in full: its name and title with a rarity gem, its
/// drawing, its type and theme, its stars with their total, then its
/// number, artist and week along the bottom.
class CollectibleCard extends StatelessWidget {
  const CollectibleCard({super.key, required this.face});

  final CardFace face;

  /// Width over height, like a trading card.
  static const aspectRatio = 5 / 7;

  /// The serif its text is printed in.
  static const font = 'CrimsonText';

  @override
  Widget build(BuildContext context) {
    final frame = face.frame;
    final card = face.card;
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Everything scales with the card, from 380 wide.
          final s = constraints.maxWidth / 380;
          final paper = BoxDecoration(
            color: _paper,
            borderRadius: BorderRadius.circular(8 * s),
            border: Border.all(color: Colors.black.withValues(alpha: 0.25), width: 2 * s),
          );
          return DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: CollectibleCard.font),
            child: Container(
              padding: EdgeInsets.all(12 * s),
              decoration: BoxDecoration(
                gradient: frame.gradient,
                borderRadius: BorderRadius.circular(18 * s),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 6 * s),
                    decoration: paper,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                card.subject,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _paperInk,
                                  fontSize: 23 * s,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6 * s,
                                  height: 1.15,
                                ),
                              ),
                              Text(
                                card.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: _paperFaint, fontSize: 14 * s),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 8 * s),
                        _Gem(color: frame.gem, size: 24 * s, tradeable: face.tradeable),
                      ],
                    ),
                  ),
                  SizedBox(height: 8 * s),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppPalette.cardboard,
                        borderRadius: BorderRadius.circular(4 * s),
                        border: Border.all(
                          color: Colors.black.withValues(alpha: 0.35),
                          width: 3 * s,
                        ),
                      ),
                      padding: EdgeInsets.all(6 * s),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: cardAspectRatio,
                          child: SketchView(card.sketch),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 8 * s),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 12 * s, vertical: 5 * s),
                    decoration: paper.copyWith(borderRadius: BorderRadius.circular(7 * s)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${face.type} — ${face.theme}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _paperInk,
                              fontSize: 15 * s,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          face.tradeable ? 'Tradeable' : 'Not tradeable',
                          style: TextStyle(color: _paperFaint, fontSize: 14 * s),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 8 * s),
                  Container(
                    padding: EdgeInsets.fromLTRB(12 * s, 5 * s, 5 * s, 5 * s),
                    decoration: paper.copyWith(borderRadius: BorderRadius.circular(7 * s)),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            label: '${face.stars} stars',
                            child: ExcludeSemantics(
                              child: Wrap(
                                children: [
                                  for (final color in face.starColors)
                                    Icon(Icons.star_rounded, size: 20 * s, color: color),
                                ],
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: 8 * s),
                        ExcludeSemantics(
                          child: _StarTotal(stars: face.stars, ring: frame.gem, scale: s),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 6 * s),
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      color: frame.ink,
                      fontSize: 13 * s,
                      fontWeight: FontWeight.w700,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4 * s),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(face.number),
                          Flexible(
                            child: Semantics(
                              label: 'Drawn by ${card.artist}',
                              child: ExcludeSemantics(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.brush_rounded, size: 13 * s, color: frame.ink),
                                    SizedBox(width: 3 * s),
                                    Flexible(
                                      child: Text(
                                        card.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Text(switch (face.week) {
                            final week? => 'Week $week',
                            null => 'Season 0',
                          }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A collectible card face down, the same for every card: only its [glow]
/// (a frame's colour, as a pack opens) tells anything about it.
class CollectibleCardBack extends StatelessWidget {
  const CollectibleCardBack({super.key, this.glow});

  final Color? glow;

  @override
  Widget build(BuildContext context) {
    final glow = this.glow;
    return AspectRatio(
      aspectRatio: CollectibleCard.aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final s = constraints.maxWidth / 380;
          return Container(
            padding: EdgeInsets.all(18 * s),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18 * s),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2B2F4A), Color(0xFF151827), Color(0xFF262A44)],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 24 * s,
                  offset: Offset(0, 10 * s),
                ),
                if (glow != null) BoxShadow(color: glow, blurRadius: 70 * s, spreadRadius: 10 * s),
              ],
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10 * s),
                border: Border.all(color: _backGold, width: 4 * s),
                gradient: const RadialGradient(colors: [Color(0xFF3A3F66), Color(0xFF1B1E33)]),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 170 * s,
                    height: 170 * s,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: _backGold, width: 4 * s),
                    ),
                    child: Icon(Icons.brush_rounded, size: 100 * s, color: _backGold),
                  ),
                  SizedBox(height: 28 * s),
                  // On two lines, centred.
                  Text(
                    'DRAWING\nDUEL',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: CollectibleCard.font,
                      fontWeight: FontWeight.w700,
                      fontSize: 40 * s,
                      height: 1.1,
                      letterSpacing: 4 * s,
                      color: _backGold,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

const _backGold = Color(0xFFD9B45A);

/// A collectible card in a grid: its frame, name, drawing, artist, number
/// and total stars, with how many of it you have ([copies], from 2 on).
class CollectibleCardTile extends StatelessWidget {
  const CollectibleCardTile({super.key, required this.face, this.copies = 1});

  final CardFace face;
  final int copies;

  @override
  Widget build(BuildContext context) {
    final frame = face.frame;
    final card = face.card;
    return Semantics(
      label:
          '${face.number} · ${card.subject} · drawn by ${card.artist} · '
          '${face.type} · ${face.stars} stars',
      child: ExcludeSemantics(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AspectRatio(
              aspectRatio: CollectibleCard.aspectRatio,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final s = constraints.maxWidth / 148;
                  return DefaultTextStyle.merge(
                    style: const TextStyle(fontFamily: CollectibleCard.font),
                    child: Container(
                      padding: EdgeInsets.all(7 * s),
                      decoration: BoxDecoration(
                        gradient: frame.gradient,
                        borderRadius: BorderRadius.circular(10 * s),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 10 * s,
                            offset: Offset(0, 4 * s),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(horizontal: 7 * s, vertical: 3 * s),
                            decoration: BoxDecoration(
                              color: _paper,
                              borderRadius: BorderRadius.circular(5 * s),
                            ),
                            child: Text(
                              card.subject,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _paperInk,
                                fontSize: 14 * s,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          SizedBox(height: 5 * s),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppPalette.cardboard,
                                borderRadius: BorderRadius.circular(3 * s),
                                border: Border.all(
                                  color: Colors.black.withValues(alpha: 0.3),
                                  width: 2 * s,
                                ),
                              ),
                              padding: EdgeInsets.all(3 * s),
                              child: Center(
                                child: AspectRatio(
                                  aspectRatio: cardAspectRatio,
                                  child: SketchView(card.sketch),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 3 * s),
                          Row(
                            key: const ValueKey('tile-artist'),
                            children: [
                              Icon(Icons.brush_rounded, size: 10 * s, color: frame.ink),
                              SizedBox(width: 3 * s),
                              Expanded(
                                child: Text(
                                  card.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: frame.ink,
                                    fontSize: 11 * s,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 3 * s),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  face.number,
                                  style: TextStyle(
                                    color: frame.ink,
                                    fontSize: 13 * s,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Container(
                                padding: EdgeInsets.symmetric(horizontal: 6 * s, vertical: 1 * s),
                                decoration: BoxDecoration(
                                  color: _paper,
                                  borderRadius: BorderRadius.circular(5 * s),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.star_rounded,
                                      size: 12 * s,
                                      color: const Color(0xFFB8860B),
                                    ),
                                    Text(
                                      ' ${face.stars}',
                                      style: TextStyle(
                                        color: _paperInk,
                                        fontSize: 13 * s,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (copies > 1)
              Positioned(
                right: -4,
                top: -8,
                child: Chip(
                  label: Text('×$copies'),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The rarity gem by a card's name; a crowned hero's or setup drawing's is
/// hollow: it doesn't trade.
class _Gem extends StatelessWidget {
  const _Gem({required this.color, required this.size, required this.tradeable});

  final Color color;
  final double size;
  final bool tradeable;

  @override
  Widget build(BuildContext context) => Icon(
    tradeable ? Icons.diamond_rounded : Icons.diamond_outlined,
    size: size,
    color: color,
    shadows: const [Shadow(color: Colors.black54, blurRadius: 1.5)],
  );
}

/// The total stars in the corner, like a stat box.
class _StarTotal extends StatelessWidget {
  const _StarTotal({required this.stars, required this.ring, required this.scale});

  final int stars;
  final Color ring;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    return Container(
      width: 58 * s,
      height: 36 * s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _paperInk,
        borderRadius: BorderRadius.circular(8 * s),
        border: Border.all(color: ring, width: 3 * s),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 16 * s, color: AppPalette.star),
          SizedBox(width: 2 * s),
          Text(
            '$stars',
            style: TextStyle(color: Colors.white, fontSize: 22 * s, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// A card you can tilt: hovering it with a mouse or dragging a finger
/// across it turns it a little in 3D, the side you point at giving way, while a
/// light reflects off it, and a [CardFrame.foil] sheen sweeps across it.
/// It eases back flat when you let go.
class TiltingCard extends StatefulWidget {
  const TiltingCard({super.key, required this.frame, required this.child});

  final CardFrame frame;
  final Widget child;

  /// The most it turns, in radians: sideways, and up or down.
  static const maxTurn = 0.21;
  static const maxTip = 0.17;

  @override
  State<TiltingCard> createState() => TiltingCardState();
}

class TiltingCardState extends State<TiltingCard> {
  /// Where the pointer is on the card, from -1 to 1 each way; zero when
  /// it's flat.
  Offset tilt = Offset.zero;
  bool get active => _active;
  bool _active = false;

  void _point(Offset local, Size size) {
    if (size.isEmpty) return;
    setState(() {
      _active = true;
      tilt = Offset(
        (local.dx / size.width * 2 - 1).clamp(-1.0, 1.0),
        (local.dy / size.height * 2 - 1).clamp(-1.0, 1.0),
      );
    });
  }

  void _letGo() => setState(() {
    _active = false;
    tilt = Offset.zero;
  });

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    Size size() => context.size ?? Size.zero;
    return MouseRegion(
      onHover: (event) => _point(event.localPosition, size()),
      onExit: (_) => _letGo(),
      child: Listener(
        onPointerDown: (event) => _point(event.localPosition, size()),
        onPointerMove: (event) => _point(event.localPosition, size()),
        onPointerUp: (_) => _letGo(),
        onPointerCancel: (_) => _letGo(),
        child: TweenAnimationBuilder<Offset>(
          tween: Tween(end: tilt),
          duration: still
              ? Duration.zero
              : _active
              ? const Duration(milliseconds: 60)
              : const Duration(milliseconds: 450),
          curve: Curves.easeOut,
          builder: (context, t, child) => Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0012)
              // The side you point at gives way, as if pressed.
              ..rotateX(t.dy * TiltingCard.maxTip)
              ..rotateY(-t.dx * TiltingCard.maxTurn),
            child: Stack(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 30,
                        offset: Offset(-t.dx * 14, 14 - t.dy * 10),
                      ),
                    ],
                  ),
                  child: child,
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: CustomPaint(
                        painter: CardShine(tilt: t, foil: widget.frame.foil, lit: _active),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// The light a tilted card catches: a glare opposite where it's pointed
/// at, and, with [foil], a rainbow band that sweeps across as it tilts.
class CardShine extends CustomPainter {
  const CardShine({required this.tilt, required this.foil, required this.lit});

  final Offset tilt;
  final double foil;

  /// Brighter while it's being tilted.
  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final glare = RadialGradient(
      center: Alignment(-tilt.dx, -tilt.dy),
      radius: 0.9,
      colors: [
        Colors.white.withValues(alpha: lit ? 0.38 : 0.12),
        Colors.white.withValues(alpha: 0),
      ],
    );
    canvas.drawRect(rect, Paint()..shader = glare.createShader(rect));
    if (foil <= 0) return;
    // The band's middle, along the diagonal, follows the tilt.
    final c = 0.5 + (tilt.dx + tilt.dy) / 4;
    final strength = foil * (lit ? 1 : 0.3);
    double at(double d) => min(1, max(0, c + d));
    final band = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Colors.transparent,
        const Color(0xFFFFECAA).withValues(alpha: 0.45 * strength),
        const Color(0xFFAAE1FF).withValues(alpha: 0.4 * strength),
        const Color(0xFFFFAAE6).withValues(alpha: 0.35 * strength),
        Colors.transparent,
      ],
      stops: [at(-0.3), at(-0.12), at(0), at(0.12), at(0.3)],
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = band.createShader(rect)
        ..blendMode = BlendMode.screen,
    );
  }

  @override
  bool shouldRepaint(CardShine old) => old.tilt != tilt || old.foil != foil || old.lit != lit;
}
