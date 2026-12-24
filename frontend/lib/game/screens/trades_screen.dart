import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/session_builder.dart';
import '../widgets/ticket_chip.dart';
import '../widgets/trading_card_tile.dart';
import 'cards_screen.dart';
import 'trade_offer_screen.dart';

/// Trades between players (`docs/concept/trading-post.md`): every open
/// trade of the server, a card put up for a copy of a card wanted, one for
/// one. The ones you can accept come first, then yours to withdraw or renew, the
/// others', and yours closed lately. **New trade** picks the card you want
/// in the album, then the card you give.
class TradesScreen extends StatefulWidget {
  const TradesScreen({super.key, required this.controller});

  final GameSession controller;

  /// "2 of 3 trades left today".
  static String tradesLeftText(int left) =>
      '$left of ${TradingPost.tradesPerDay} trades left today';

  /// "Expires in 23 h", "Expires in 40 min".
  static String expiresText(DateTime expiresAt, DateTime now) {
    final left = expiresAt.difference(now);
    if (left.inHours >= 1) return 'Expires in ${left.inHours} h';
    return 'Expires in ${left.inMinutes.clamp(1, 59)} min';
  }

  /// The widest a trade's tile gets in the grid.
  static const maxTileWidth = 380.0;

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
    if (board != null) await _see();
  }

  /// Your trades that were accepted are here to see, so the notification
  /// board needn't tell any more. If that can't be sent, it still does.
  Future<void> _see() async {
    final accepted = widget.controller.tradingPost?.acceptedTrades ?? const [];
    if (accepted.isEmpty) return;
    try {
      await widget.controller.seeTrades(accepted);
    } catch (_) {}
  }

  Future<void> _answer(Trade trade, TradeAnswer answer) async {
    TradeBoard? board;
    await runGameAction(context, () async {
      board = await widget.controller.answerTrade(trade, answer);
    });
    if (!mounted || board == null) return;
    setState(() => _board = board);
    await _see();
  }

  /// A new trade: the card you want, picked in the album, then the card
  /// you give.
  Future<void> _newTrade(TradeBoard board) async {
    final c = widget.controller;
    final sent = await Navigator.of(context).push(
      MaterialPageRoute<TradeBoard>(
        builder: (_) => CardsScreen(
          controller: c,
          onPick: (context, wanted) async {
            final sent = await Navigator.of(context).push(
              MaterialPageRoute<TradeBoard>(
                builder: (_) => TradeOfferScreen(controller: c, board: board, wanted: wanted),
              ),
            );
            if (sent != null && context.mounted) Navigator.of(context).pop(sent);
          },
        ),
      ),
    );
    if (!mounted || sent == null) return;
    setState(() => _board = sent);
    await _see();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    Widget renew(TradeBoard board, Trade trade) => BusyButton.text(
      onPressed: board.tradesLeft == 0 ? null : () => _answer(trade, TradeAnswer.renew),
      child: const Text('Renew'),
    );
    return SessionBuilder(
      listenable: c,
      builder: (context) {
        final board = _board;
        final text = Theme.of(context).textTheme;
        final now = DateTime.now();
        List<Widget> section(String title, String? note, List<Trade> trades) => [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$title (${trades.length})', style: text.titleMedium),
                  if (note != null) Text(note, style: text.bodySmall),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: TradesScreen.maxTileWidth,
                mainAxisExtent: TradeTile.height,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: trades.length,
              itemBuilder: (context, i) {
                final trade = trades[i];
                return TradeTile(
                  key: ValueKey('trade-${trade.id}'),
                  trade: trade,
                  now: now,
                  weekOf: c.weekOf,
                  offeredCopies: trade.mine && trade.isOpen
                      ? board!.copiesOf(trade.offered.card.id)
                      : null,
                  action: switch (trade) {
                    Trade(isOpen: false) => board!.canRenew(trade) ? renew(board, trade) : null,
                    // Side by side, also in the narrowest tiles.
                    Trade(mine: true) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          BusyButton.text(
                            onPressed: () => _answer(trade, TradeAnswer.withdraw),
                            child: const Text('Withdraw'),
                          ),
                          renew(board!, trade),
                        ],
                      ),
                    ),
                    Trade(canAccept: true) => BusyButton(
                      onPressed: board!.tradesLeft == 0
                          ? null
                          : () => _answer(trade, TradeAnswer.accept),
                      child: const Text('Accept +${TradingPost.tradeAcceptStars} ★'),
                    ),
                    _ => null,
                  },
                );
              },
            ),
          ),
        ];
        return Scaffold(
          appBar: AppBar(
            title: const Text('Trades'),
            actions: [
              // Celebrates the star for accepting a trade.
              TicketChip(tickets: c.tickets, stars: c.stars),
              const SizedBox(width: 12),
            ],
          ),
          floatingActionButton: board == null
              ? null
              : FloatingActionButton.extended(
                  onPressed: board.tradesLeft == 0 ? null : () => _newTrade(board),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('New trade'),
                ),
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
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                        sliver: SliverToBoxAdapter(
                          child: Wrap(
                            spacing: 16,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.swap_horiz_rounded, size: 20),
                                  const SizedBox(width: 6),
                                  Text(
                                    TradesScreen.tradesLeftText(board.tradesLeft),
                                    style: text.labelLarge,
                                  ),
                                ],
                              ),
                              Text(
                                'One card for one. A trade stays open '
                                '${TradingPost.tradeHours} hours.',
                                style: text.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (board.trades.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.all(32),
                              child: Text(
                                'No trades yet. Put one up: pick a card you want in the album, '
                                'then a card of yours to give for it.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                      if (board.forYou.isNotEmpty)
                        ...section('You can accept', 'You have the card they want.', board.forYou),
                      if (board.yours.isNotEmpty) ...section('Your trades', null, board.yours),
                      if (board.others.isNotEmpty)
                        ...section(
                          'Open trades',
                          "You don't have the cards they want yet.",
                          board.others,
                        ),
                      if (board.lately.isNotEmpty) ...section('Lately', null, board.lately),
                      // Room for the button.
                      const SliverToBoxAdapter(child: SizedBox(height: 96)),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// A trade: who put it up and when it expires (or how it ended), the card
/// they give and the card they want side by side, and what you can do
/// with it.
class TradeTile extends StatelessWidget {
  const TradeTile({
    super.key,
    required this.trade,
    required this.now,
    required this.weekOf,
    this.offeredCopies,
    this.action,
  });

  final Trade trade;
  final DateTime now;
  final int Function(int day) weekOf;

  /// How many of the offered card you have, while it's yours; else null.
  final int? offeredCopies;
  final Widget? action;

  /// Its height in the grid.
  static const height = 340.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final owner = trade.mine ? 'You' : trade.owner.name;
    final status = switch (trade) {
      Trade(isOpen: true) => TradesScreen.expiresText(trade.expiresAt, now),
      Trade(status: TradeStatus.accepted, :final receiver?) =>
        trade.mine ? 'Accepted by ${receiver.name}' : 'You accepted it',
      _ => trade.status.label,
    };
    return Card(
      margin: EdgeInsets.zero,
      color: trade.canAccept ? scheme.primaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(radius: 14, child: Text(owner.characters.first)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    owner,
                    style: text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(status, style: text.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _Side(
                      label: trade.mine ? 'You give' : 'Gives',
                      child: TradingCardTile(
                        card: trade.offered,
                        week: weekOf(trade.offered.week),
                        copies: offeredCopies,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.swap_horiz_rounded, color: scheme.primary),
                  ),
                  Expanded(
                    child: _Side(
                      label: trade.mine ? 'You want' : 'Wants',
                      child: AlbumTile(entry: trade.wanted, week: weekOf(trade.wanted.week)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: Align(
                alignment: Alignment.centerRight,
                child:
                    action ??
                    Text(
                      trade.isOpen && !trade.mine ? "You don't have this card" : '',
                      style: text.bodySmall,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A side of a trade: a label over its card.
class _Side extends StatelessWidget {
  const _Side({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Expanded(child: Center(child: child)),
      ],
    );
  }
}
