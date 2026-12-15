import 'models.dart';

/// The Trading Post (`docs/concept/trading-post.md`): a week's challengers
/// become cards in the fourth week of their cycle, a week after their
/// campaign world opened. Every day brings a pack of [packSize] cards.
abstract final class TradingPost {
  /// The cards in the daily pack.
  static const packSize = 5;

  /// A card is silver from this many stars, gold from the second; common
  /// below.
  static const silverStars = 6;
  static const goldStars = 10;

  /// A week's cards come this many days after its Arena's last day.
  static const opensAfterArena = 8;
}

/// A card's rarity, from its challenger's stars in its campaign world.
enum CardRarity {
  common('Common'),
  silver('Silver'),
  gold('Gold');

  const CardRarity(this.label);

  final String label;

  static CardRarity ofStars(int stars) => stars >= TradingPost.goldStars
      ? gold
      : stars >= TradingPost.silverStars
      ? silver
      : common;
}

/// What a card's challenger was in its campaign world.
enum CardRole {
  boss('Boss'),
  enemy('Enemy'),
  dud('Dud');

  const CardRole(this.label);

  final String label;
}

/// A card you own: a challenger as its campaign world froze it.
class TradingCard {
  const TradingCard({
    required this.id,
    required this.card,
    required this.week,
    required this.day,
    required this.role,
    required this.stars,
    required this.rarity,
  });

  final String id;
  final CharacterCard card;

  /// The last day of its challenger's week, and the day you got it.
  final int week;
  final int day;
  final CardRole role;

  /// Its challenger's own, boost and Arena stars in its world.
  final int stars;
  final CardRarity rarity;
}

/// The Trading Post today ([GameSession.tradingPost]).
class TradingPostStatus {
  const TradingPostStatus({required this.opensOn, required this.open, required this.packReady});

  /// The day it opens (or opened): when the first week's cards come.
  final int opensOn;
  final bool open;

  /// Today's pack is there to open.
  final bool packReady;

  @override
  bool operator ==(Object other) =>
      other is TradingPostStatus && other.opensOn == opensOn && other.open == open && other.packReady == packReady;

  @override
  int get hashCode => Object.hash(opensOn, open, packReady);
}

/// Your cards, and the pack you just opened.
class TradingPostCards {
  const TradingPostCards({required this.status, required this.cards, this.opened = const []});

  final TradingPostStatus status;

  /// Your cards, the latest pack's first.
  final List<TradingCard> cards;

  /// The pack you just opened, in its order; empty otherwise.
  final List<TradingCard> opened;
}
