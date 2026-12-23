import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import 'sketch_canvas.dart';

/// A collectible card's frame: a card's rarity (its type), or a crowned
/// hero's or setup drawing's (which doesn't trade), by its rarity.
enum CardFrame {
  dud(
    gem: AppPalette.cardDud,
    ink: Color(0xFFF4F6F8),
    foil: 0,
    pattern: CardPattern.dots,
    colors: [Color(0xFF7D8995), Color(0xFF56616C)],
  ),
  enemy(
    gem: AppPalette.cardEnemy,
    ink: Color(0xFFEEF5FF),
    foil: 0.45,
    pattern: CardPattern.chevrons,
    colors: [
      Color(0xFF6FA8E6),
      Color(0xFF1F4F8A),
      Color(0xFF8BBBF0),
      Color(0xFF173C6B),
      Color(0xFF4F86C6),
    ],
  ),
  boss(
    gem: AppPalette.cardBoss,
    ink: Color(0xFFFFF1E0),
    foil: 0.8,
    pattern: CardPattern.scales,
    colors: [
      Color(0xFFFF7A5C),
      Color(0xFF8E1418),
      Color(0xFFFFA070),
      Color(0xFF5E0A0E),
      Color(0xFFD8342C),
    ],
  ),
  // A crowned hero's or setup drawing's, by its rarity: it doesn't trade.
  basic(
    pattern: CardPattern.sparkles,
    gem: AppPalette.rarityBasic,
    ink: Color(0xFFF4F6F8),
    foil: 0.25,
    tradeable: false,
    colors: [Color(0xFF9AA5B0), Color(0xFF5F6A75), Color(0xFF8A96A2)],
  ),
  adventurer(
    pattern: CardPattern.sparkles,
    gem: AppPalette.rarityAdventurer,
    ink: Color(0xFFEFFFF6),
    foil: 0.35,
    tradeable: false,
    colors: [Color(0xFF5FCB98), Color(0xFF1F7A51), Color(0xFF45B07E)],
  ),
  hero(
    pattern: CardPattern.sparkles,
    gem: AppPalette.rarityHero,
    ink: Color(0xFFF3ECFF),
    foil: 0.45,
    tradeable: false,
    colors: [Color(0xFF9A6CE8), Color(0xFF4A2A8C), Color(0xFF8A5CF0)],
  ),
  legend(
    pattern: CardPattern.sparkles,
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
    this.pattern = CardPattern.none,
    this.tradeable = true,
  });

  /// The rarity gem's colour, by the name.
  final Color gem;

  /// Text printed straight on the frame.
  final Color ink;

  /// How strongly a foil sheen sweeps across it as it tilts: none for a
  /// dud.
  final double foil;
  final List<Color> colors;

  /// The pattern printed over it: a card's by its type, sparkles on every
  /// crowned hero's and setup drawing's, in its own colours.
  final CardPattern pattern;

  /// A card's frame, which trades; not a crowned hero's or setup drawing's.
  final bool tradeable;

  static CardFrame of(CardRarity rarity) => switch (rarity) {
    CardRarity.dud => dud,
    CardRarity.enemy => enemy,
    CardRarity.boss => boss,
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
    this.band,
    this.week,
    this.sleeved = false,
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
    band: StarBand.of(card.stars),
    week: week,
    sleeved: card.sleeved,
  );

  /// An album entry you have, a card or not, from its [week] number.
  factory CardFace.ofEntry(AlbumEntry entry, CharacterCard card, {required int week}) {
    final rarity = entry.rarity ?? card.rarity;
    return switch (entry.kind) {
      AlbumKind.card => CardFace(
        card: card,
        frame: CardFrame.of(entry.cardRarity ?? CardRarity.dud),
        type: (entry.role ?? CardRole.enemy).label,
        theme: (entry.theme ?? card.scenery).label,
        number: entry.label,
        stars: entry.stars ?? 0,
        starParts: entry.starParts,
        band: StarBand.of(entry.stars ?? 0),
        week: week,
        sleeved: entry.sleeved,
      ),
      AlbumKind.hero => CardFace(
        card: card,
        frame: CardFrame.ofRarity(rarity),
        type: rarity.label,
        theme: (entry.theme ?? card.scenery).label,
        number: entry.label,
        stars: rarity.stars,
        week: week,
        sleeved: entry.sleeved,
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

  /// A card's star marker's band, by its stars; none for a hero or setup
  /// drawing.
  final StarBand? band;

  /// Its week number; null for a setup drawing.
  final int? week;

  /// A card sleeved with its day's other cards, or a hero of a sleeved day:
  /// it shows in its sleeve ([CardSleeve]).
  final bool sleeved;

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
    return CardSleeve(
      sleeved: face.sleeved,
      radius: 18 / 380,
      child: AspectRatio(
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
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  gradient: frame.gradient,
                  borderRadius: BorderRadius.circular(18 * s),
                ),
                child: CustomPaint(
                  painter: CardPatternPainter(frame.pattern, color: frame.ink),
                  child: Padding(
                    padding: EdgeInsets.all(12 * s),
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
                                child: _StarTotal(
                                  stars: face.stars,
                                  ring: frame.gem,
                                  band: face.band,
                                  scale: s,
                                ),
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
                ),
              ),
            );
          },
        ),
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
/// and total stars, with how many of it you have ([copies], "×1" too; null
/// for a card that isn't yours, or where the count says nothing).
class CollectibleCardTile extends StatelessWidget {
  const CollectibleCardTile({super.key, required this.face, this.copies});

  final CardFace face;
  final int? copies;

  @override
  Widget build(BuildContext context) {
    final frame = face.frame;
    final card = face.card;
    return Semantics(
      label:
          '${face.number} · ${card.subject} · drawn by ${card.artist} · '
          '${face.type} · ${face.stars} stars${face.sleeved ? ' · sleeved' : ''}'
          '${copies == null ? '' : ' · you have $copies'}',
      child: ExcludeSemantics(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CardSleeve(
              sleeved: face.sleeved,
              radius: 10 / 148,
              sealLeft: copies != null,
              child: AspectRatio(
                aspectRatio: CollectibleCard.aspectRatio,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final s = constraints.maxWidth / 148;
                    return DefaultTextStyle.merge(
                      style: const TextStyle(fontFamily: CollectibleCard.font),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10 * s),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 10 * s,
                              offset: Offset(0, 4 * s),
                            ),
                          ],
                        ),
                        child: Container(
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            gradient: frame.gradient,
                            borderRadius: BorderRadius.circular(10 * s),
                          ),
                          child: CustomPaint(
                            painter: CardPatternPainter(frame.pattern, color: frame.ink),
                            child: Padding(
                              padding: EdgeInsets.all(7 * s),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 7 * s,
                                      vertical: 3 * s,
                                    ),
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
                                        key: const ValueKey('tile-stars'),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 6 * s,
                                          vertical: 1 * s,
                                        ),
                                        decoration: BoxDecoration(
                                          color: face.band == null ? _paper : null,
                                          gradient: face.band?.gradient,
                                          borderRadius: BorderRadius.circular(5 * s),
                                          border: face.band == null
                                              ? null
                                              : Border.all(color: _paperInk.withValues(alpha: 0.5)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.star_rounded,
                                              size: 12 * s,
                                              color: face.band?.star ?? const Color(0xFFB8860B),
                                            ),
                                            Text(
                                              ' ${face.stars}',
                                              style: TextStyle(
                                                color: face.band?.ink ?? _paperInk,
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
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            if (copies != null)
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

/// The total stars in the corner, like a stat box; a card's is its star
/// marker, in its [band]'s colour, like a set symbol's.
class _StarTotal extends StatelessWidget {
  const _StarTotal({required this.stars, required this.ring, required this.scale, this.band});

  final int stars;
  final Color ring;
  final StarBand? band;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    final band = this.band;
    return Container(
      key: const ValueKey('star-total'),
      width: 58 * s,
      height: 36 * s,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: band == null ? _paperInk : null,
        gradient: band?.gradient,
        borderRadius: BorderRadius.circular(8 * s),
        border: Border.all(color: ring, width: 3 * s),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 16 * s, color: band?.star ?? AppPalette.star),
          SizedBox(width: 2 * s),
          Text(
            '$stars',
            style: TextStyle(
              color: band?.ink ?? Colors.white,
              fontSize: 22 * s,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// A card in its sleeve, once its day is sleeved: a clear, glossy sleeve
/// with a silver edge over the card, a sheen across it, and a small seal in
/// its top right corner, or its left one with [sealLeft], where a tile's
/// count takes the right one. [radius] is the card's corner radius over its width.
class CardSleeve extends StatelessWidget {
  const CardSleeve({
    super.key,
    required this.sleeved,
    required this.radius,
    this.sealLeft = false,
    required this.child,
  });

  final bool sleeved;
  final double radius;
  final bool sealLeft;
  final Widget child;

  /// The sleeve's silver edge, its light inner line, and its seal.
  static const edge = Color(0xFFA9B6C6);
  static const shine = Color(0xFFF4F7FB);
  static const seal = Color(0xFF2B3442);

  @override
  Widget build(BuildContext context) {
    if (!sleeved) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 148.0;
        final r = radius * w;
        final width = max(2.0, w / 50);
        return Stack(
          key: const ValueKey('card-sleeve'),
          clipBehavior: Clip.none,
          children: [
            // A silver glow around the sleeve, behind the card.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(r),
                  boxShadow: [BoxShadow(color: edge.withValues(alpha: 0.7), blurRadius: w / 25)],
                ),
              ),
            ),
            child,
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(r),
                    border: Border.all(color: edge, width: width),
                    // A faint sheen across the sleeve.
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(alpha: 0.16),
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0.1),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const [0, 0.22, 0.6, 0.68, 0.76],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.all(width),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(max(0, r - width)),
                      border: Border.all(color: shine, width: max(1, width / 2)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: sealLeft ? -w * 0.03 : null,
              right: sealLeft ? null : -w * 0.03,
              top: -w * 0.03,
              child: IgnorePointer(
                child: Semantics(
                  label: 'Sleeved',
                  child: Container(
                    padding: EdgeInsets.all(w / 80),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: seal,
                      border: Border.all(color: shine, width: max(1, w / 120)),
                    ),
                    child: Icon(Icons.verified_rounded, size: max(10, w / 10), color: shine),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// How a star marker of a band looks: black, silver, gold or orange
/// silver, with its star and number printed in a colour that reads on it.
extension StarBandLook on StarBand {
  List<Color> get colors => switch (this) {
    StarBand.black => const [Color(0xFF3A3A42), AppPalette.starBlack, Color(0xFF111114)],
    StarBand.silver => const [Color(0xFFF2F5F8), AppPalette.starSilver, Color(0xFF8F9DAB)],
    StarBand.gold => const [Color(0xFFFFE08A), AppPalette.starGold, Color(0xFFB07812)],
    StarBand.orange => const [
      Color(0xFFFF8A2A),
      AppPalette.starOrange,
      Color(0xFFF2F5F8),
      Color(0xFFE5600E),
      Color(0xFFB8440A),
    ],
  };

  /// Orange silver's silver streaks across it, between its oranges.
  Gradient get gradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: colors,
    stops: this == StarBand.orange ? const [0, 0.35, 0.5, 0.65, 1] : null,
  );

  /// The number's colour.
  Color get ink => switch (this) {
    StarBand.black => Colors.white,
    StarBand.silver => const Color(0xFF1F2630),
    StarBand.gold => const Color(0xFF3A2A05),
    StarBand.orange => const Color(0xFF3A1505),
  };

  /// The star's colour.
  Color get star => switch (this) {
    StarBand.black => AppPalette.star,
    _ => ink,
  };
}

/// The pattern printed over a card's frame, by its type: specks for a dud,
/// chevrons for an enemy, dragon scales for a boss; sparkles for a crowned
/// hero or setup drawing.
enum CardPattern { none, dots, chevrons, scales, sparkles }

/// Paints a [CardPattern] faintly, in [color], scaled to the card.
class CardPatternPainter extends CustomPainter {
  const CardPatternPainter(this.pattern, {required this.color});

  final CardPattern pattern;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    switch (pattern) {
      case CardPattern.none:
        return;
      case CardPattern.dots:
        // Halftone specks, every other row shifted.
        final paint = Paint()..color = color.withValues(alpha: 0.16);
        final step = w / 14;
        var row = 0;
        for (var y = step / 2; y < size.height; y += step, row++) {
          for (var x = row.isEven ? step / 2 : step; x < w + step; x += step) {
            canvas.drawCircle(Offset(x, y), w / 110, paint);
          }
        }
      case CardPattern.chevrons:
        // Rows of chevrons pointing up, like a banner's stripes.
        final paint = Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w / 90
          ..strokeJoin = StrokeJoin.miter;
        final step = w / 8;
        for (var y = 0.0; y < size.height + step; y += step / 1.6) {
          final path = Path()..moveTo(-step, y + step / 2);
          for (var x = -step; x < w + step; x += step) {
            path
              ..lineTo(x + step / 2, y)
              ..lineTo(x + step, y + step / 2);
          }
          canvas.drawPath(path, paint);
        }
      case CardPattern.scales:
        // Overlapping dragon scales, every other row shifted by half a scale.
        final paint = Paint()
          ..color = color.withValues(alpha: 0.2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w / 110;
        final r = w / 18;
        var row = 0;
        for (var y = 0.0; y < size.height + r; y += r * 0.9, row++) {
          for (var x = row.isEven ? 0.0 : r; x < w + 2 * r; x += 2 * r) {
            canvas.drawArc(Rect.fromCircle(center: Offset(x, y), radius: r), 0, pi, false, paint);
          }
        }
      case CardPattern.sparkles:
        // Four-pointed sparkles, staggered, every other one smaller.
        final paint = Paint()..color = color.withValues(alpha: 0.28);
        final step = w / 9;
        var row = 0;
        for (var y = step / 2; y < size.height + step; y += step, row++) {
          var i = 0;
          for (var x = row.isEven ? step / 2 : step; x < w + step; x += step, i++) {
            final r = (row + i).isEven ? w / 42 : w / 70;
            final t = r / 4;
            canvas.drawPath(
              Path()
                ..moveTo(x, y - r)
                ..lineTo(x + t, y - t)
                ..lineTo(x + r, y)
                ..lineTo(x + t, y + t)
                ..lineTo(x, y + r)
                ..lineTo(x - t, y + t)
                ..lineTo(x - r, y)
                ..lineTo(x - t, y - t)
                ..close(),
              paint,
            );
          }
        }
    }
  }

  @override
  bool shouldRepaint(CardPatternPainter old) => old.pattern != pattern || old.color != color;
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
