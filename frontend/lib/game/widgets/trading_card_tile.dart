import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../rules/trading_post.dart';
import 'card_art.dart';

/// A card's frame color, by its rarity.
Color cardRarityColor(CardRarity rarity) => switch (rarity) {
  CardRarity.common => AppPalette.cardCommon,
  CardRarity.silver => AppPalette.cardSilver,
  CardRarity.gold => AppPalette.cardGold,
};

/// A Trading Post card: its challenger in a frame of its rarity's color,
/// with its rarity, role and stars, and how many of it you have
/// ([copies], shown from 2 on).
class TradingCardTile extends StatelessWidget {
  const TradingCardTile({super.key, required this.card, required this.week, this.copies = 1});

  final TradingCard card;

  /// Its challenger's week number.
  final int week;
  final int copies;

  /// E.g. "Gold · Boss · 11 ★".
  static String label(TradingCard card) => '${card.rarity.label} · ${card.role.label} · ${card.stars} ★';

  @override
  Widget build(BuildContext context) {
    final color = cardRarityColor(card.rarity);
    final text = Theme.of(context).textTheme;
    final character = card.card;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: card.rarity == CardRarity.common ? 2 : 4),
        boxShadow: [if (card.rarity == CardRarity.gold) BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 12)],
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Standee(card: character, width: 110),
                if (copies > 1)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Chip(
                      label: Text('×$copies'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Nameplate(name: character.subject, title: character.title, compact: true),
            const SizedBox(height: 4),
            Text(
              label(card),
              style: text.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            Text('Week $week · by ${character.artist}', style: text.labelSmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
