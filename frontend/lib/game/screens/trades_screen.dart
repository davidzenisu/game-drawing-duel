import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/session_builder.dart';
import '../widgets/trading_card_tile.dart';
import 'trade_offer_screen.dart';

/// Trades with other players (`docs/concept/trading-post.md`): the offers
/// made to you, to accept or decline; yours, to withdraw while they wait;
/// the players to make one to, with their cards; and the trades answered
/// lately.
class TradesScreen extends StatefulWidget {
  const TradesScreen({super.key, required this.controller});

  final GameSession controller;

  /// "2 of 3 trades left today".
  static String tradesLeftText(int left) =>
      '$left of ${TradingPost.tradesPerDay} trades left today';

  /// "Expires tomorrow", "Expires in 2 days", for an offer on [day].
  static String expiresText(Trade trade, int day) => switch (trade.expiresOn - day) {
    <= 1 => 'Expires tomorrow',
    final n => 'Expires in $n days',
  };

  @override
  State<TradesScreen> createState() => _TradesScreenState();
}

class _TradesScreenState extends State<TradesScreen> {
  TradeBoard? _board;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final board = await runGameQuery(context, widget.controller.trades);
    if (!mounted) return;
    setState(() {
      _board = board ?? _board;
      _loading = false;
    });
  }

  Future<void> _answer(Trade trade, TradeAnswer answer) async {
    TradeBoard? board;
    await runGameAction(context, () async {
      board = await widget.controller.answerTrade(trade, answer);
    });
    if (!mounted || board == null) return;
    setState(() => _board = board);
  }

  Future<void> _offer(TradeBoard board, Trader trader) async {
    final sent = await Navigator.of(context).push(
      MaterialPageRoute<TradeBoard>(
        builder: (_) =>
            TradeOfferScreen(controller: widget.controller, board: board, trader: trader),
      ),
    );
    if (!mounted || sent == null) return;
    setState(() => _board = sent);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return SessionBuilder(
      listenable: c,
      builder: (context) {
        final board = _board;
        final text = Theme.of(context).textTheme;
        return Scaffold(
          appBar: AppBar(title: const Text('Trades')),
          body: _loading && board == null
              ? const Center(child: CircularProgressIndicator())
              : board == null
              ? Center(
                  child: TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Trade your cards with the other players: offer some of yours for some '
                                'of theirs, or give them away. An offer waits '
                                '${TradingPost.tradeOfferDays} days for an answer.',
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Icon(Icons.swap_horiz_rounded, size: 20),
                                  const SizedBox(width: 6),
                                  Text(
                                    TradesScreen.tradesLeftText(board.tradesLeft),
                                    style: text.labelLarge,
                                  ),
                                ],
                              ),
                              if (board.offersForYou.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text('Offers for you', style: text.titleMedium),
                                for (final trade in board.offersForYou)
                                  _TradeCard(
                                    trade: trade,
                                    day: c.day,
                                    weekOf: c.weekOf,
                                    actions: [
                                      BusyButton.text(
                                        onPressed: () => _answer(trade, TradeAnswer.decline),
                                        child: const Text('Decline'),
                                      ),
                                      BusyButton(
                                        onPressed: board.tradesLeft == 0
                                            ? null
                                            : () => _answer(trade, TradeAnswer.accept),
                                        child: const Text('Accept'),
                                      ),
                                    ],
                                  ),
                              ],
                              if (board.yourOffers.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text('Your offers', style: text.titleMedium),
                                for (final trade in board.yourOffers)
                                  _TradeCard(
                                    trade: trade,
                                    day: c.day,
                                    weekOf: c.weekOf,
                                    actions: [
                                      BusyButton.text(
                                        onPressed: () => _answer(trade, TradeAnswer.withdraw),
                                        child: const Text('Withdraw'),
                                      ),
                                    ],
                                  ),
                              ],
                              const SizedBox(height: 16),
                              Text('Trade with', style: text.titleMedium),
                              if (board.traders.isEmpty)
                                const Card(
                                  child: ListTile(title: Text('Nobody to trade with yet')),
                                ),
                              for (final trader in board.traders)
                                Card(
                                  child: ListTile(
                                    leading: CircleAvatar(
                                      child: Text(trader.player.name.characters.first),
                                    ),
                                    title: Text(trader.player.name),
                                    subtitle: Text(switch (trader.cards.length) {
                                      0 => 'No cards yet',
                                      1 => '1 card',
                                      final n => '$n cards',
                                    }),
                                    trailing: const Icon(Icons.chevron_right_rounded),
                                    onTap: () => _offer(board, trader),
                                  ),
                                ),
                              if (board.answered.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text('Lately', style: text.titleMedium),
                                for (final trade in board.answered)
                                  _TradeCard(trade: trade, day: c.day, weekOf: c.weekOf),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// A trade: who it's with, the cards you get and those you give, where it
/// stands, and what you can do with it.
class _TradeCard extends StatelessWidget {
  const _TradeCard({
    required this.trade,
    required this.day,
    required this.weekOf,
    this.actions = const [],
  });

  final Trade trade;
  final int day;
  final int Function(int day) weekOf;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = trade.partner.name;
    return Card(
      key: ValueKey('trade-${trade.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trade.incoming ? 'From $name' : 'To $name', style: text.titleSmall),
            Text(
              trade.isOpen ? TradesScreen.expiresText(trade, day) : trade.status.label,
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            _Side(label: 'You get', cards: trade.youGet, weekOf: weekOf),
            const SizedBox(height: 8),
            _Side(label: 'You give', cards: trade.youGive, weekOf: weekOf),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.end, spacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// One side of a trade: its cards, small, or "Nothing" (the other side
/// is a gift, or a request).
class _Side extends StatelessWidget {
  const _Side({required this.label, required this.cards, required this.weekOf});

  final String label;
  final List<TradingCard> cards;
  final int Function(int day) weekOf;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelLarge),
        const SizedBox(height: 4),
        if (cards.isEmpty)
          Text('Nothing', style: text.bodySmall)
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final card in cards)
                SizedBox(
                  width: 84,
                  child: TradingCardTile(card: card, week: weekOf(card.week)),
                ),
            ],
          ),
      ],
    );
  }
}
