import 'package:flutter/material.dart';

import '../rules/themes.dart';
import '../rules/trading_post.dart';
import '../widgets/army_card_tile.dart';
import '../widgets/trading_card_tile.dart';
import 'cards_screen.dart';
import 'trades_screen.dart';

/// The cards of the hero's week that help meet an order of a call to arms:
/// yours, tapped to put in the army, then the ones you could trade for, with
/// how many players have them, tapped to put up a trade (or to see the open
/// trade that gives one).
class FindArmyCardsSheet extends StatelessWidget {
  const FindArmyCardsSheet({
    super.key,
    required this.title,
    required this.text,
    required this.week,
    required this.yours,
    required this.missing,
    required this.wanted,
    required this.board,
    required this.replaces,
    required this.blocked,
    required this.onPick,
    required this.onOffer,
    required this.onTrades,
  });

  /// The order, and what it asks for.
  final String title;
  final String text;

  /// The hero's week's number.
  final int week;
  final List<TradingCard> yours;
  final List<AlbumEntry> missing;

  /// The challengers the call wants.
  final Set<String> wanted;
  final TradeBoard board;

  /// The title of the army's card of a theme, whose place a card of it takes.
  final String? Function(DailyTheme theme) replaces;

  /// Why a card can't join the army now, if so.
  final String? Function(TradingCard card) blocked;
  final void Function(TradingCard card) onPick;
  final void Function(AlbumEntry entry) onOffer;
  final VoidCallback onTrades;

  /// "2 players have it", as far as they could trade it now.
  static String holdersText(int holders) => switch (holders) {
    0 => 'Nobody has it to trade',
    1 => '1 player has it',
    _ => '$holders players have it',
  };

  /// Another player's open trade that gives [entry], one you can accept
  /// first.
  Trade? _tradeOf(AlbumEntry entry) =>
      [...board.forYou, ...board.others].where((t) => t.offered.card.id == entry.id).firstOrNull;

  Widget _missing(AlbumEntry entry) {
    final trade = _tradeOf(entry);
    final holders = entry.holders;
    return ArmyCardTile(
      key: ValueKey('find-card-${entry.id}'),
      onTap: board.tradesLeft == 0
          ? null
          : trade != null && trade.canAccept
          ? onTrades
          : () => onOffer(entry),
      notes: [
        entry.theme!.label,
        if (wanted.contains(entry.id)) 'Wanted',
        if (replaces(entry.theme!) case final title?) 'Replaces $title',
        if (trade != null)
          '${trade.owner.name} gives it for ${trade.canAccept ? 'your ' : ''}${trade.wanted.title}',
      ],
      // The one up in that trade isn't counted.
      detail: holders != null && (holders > 0 || trade == null) ? holdersText(holders) : null,
      child: SizedBox(
        height: 200,
        child: AlbumTile(entry: entry, week: week),
      ),
    );
  }

  Widget _yours(TradingCard card) {
    final reason = blocked(card);
    return ArmyCardTile(
      key: ValueKey('find-card-${card.card.id}'),
      onTap: reason == null ? () => onPick(card) : null,
      notes: [
        card.theme.label,
        if (board.upForTrade.contains(card.id)) 'Up for trade',
        if (replaces(card.theme) case final title?) 'Replaces $title',
        ?reason,
      ],
      child: TradingCardTile(card: card, week: week, copies: board.copiesOf(card.card.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    List<Widget> group(String title, String note, List<Widget> tiles) => [
      const SizedBox(height: 16),
      Text('$title (${tiles.length})', style: styles.titleSmall),
      Text(note, style: styles.bodySmall),
      // Room for the counts, which stick out of the cards.
      const SizedBox(height: 16),
      Wrap(spacing: 12, runSpacing: 16, alignment: WrapAlignment.center, children: tiles),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: styles.titleMedium),
          const SizedBox(height: 4),
          Text(text, style: styles.bodyMedium),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...group(
                    'You have',
                    yours.isEmpty
                        ? 'None of your cards of week $week that can join helps with this.'
                        : 'Tap one to put it in your army.',
                    [for (final card in yours) _yours(card)],
                  ),
                  ...group(
                    'You could trade for',
                    missing.isEmpty
                        ? "No card you're missing helps with this."
                        : board.tradesLeft == 0
                        ? "You've made your ${TradingPost.tradesPerDay} trades for today."
                        : 'Tap one to pick the card you give for it. '
                              '${TradesScreen.tradesLeftText(board.tradesLeft)}.',
                    [for (final entry in missing) _missing(entry)],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
