import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../rules/trading_post.dart';
import 'collectible_card.dart';

/// A card's rarity colour.
Color cardRarityColor(CardRarity rarity) => switch (rarity) {
  CardRarity.common => AppPalette.cardCommon,
  CardRarity.silver => AppPalette.cardSilver,
  CardRarity.gold => AppPalette.cardGold,
};

/// A Trading Post card as a reduced collectible card
/// ([CollectibleCardTile]), with how many of it you have ([copies], shown
/// from 2 on).
class TradingCardTile extends StatelessWidget {
  const TradingCardTile({super.key, required this.card, required this.week, this.copies = 1});

  final TradingCard card;

  /// Its challenger's week number.
  final int week;
  final int copies;

  /// E.g. "Gold · Boss · 11 ★".
  static String label(TradingCard card) =>
      '${card.rarity.label} · ${card.role.label} · ${card.stars} ★';

  @override
  Widget build(BuildContext context) => CollectibleCardTile(
    face: CardFace.ofCard(card, week: week),
    copies: copies,
  );
}
