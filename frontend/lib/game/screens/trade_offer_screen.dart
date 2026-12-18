import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/trading_card_tile.dart';

/// Making a trade offer to another player ([trader]): their cards you ask
/// for and yours you give, either side empty (a request, or a gift). Pops
/// with your trades once it's sent.
class TradeOfferScreen extends StatefulWidget {
  const TradeOfferScreen({
    super.key,
    required this.controller,
    required this.board,
    required this.trader,
  });

  final GameSession controller;
  final TradeBoard board;
  final Trader trader;

  /// "You give 2 · You get 1".
  static String summary({required int give, required int get}) => 'You give $give · You get $get';

  @override
  State<TradeOfferScreen> createState() => _TradeOfferScreenState();
}

class _TradeOfferScreenState extends State<TradeOfferScreen> {
  final _asked = <String>{};
  final _offered = <String>{};

  void _toggle(Set<String> side, TradingCard card) {
    setState(() {
      if (!side.remove(card.id) && side.length < TradingPost.tradeMaxCards) side.add(card.id);
    });
  }

  Future<void> _send() async {
    TradeBoard? sent;
    await runGameAction(context, () async {
      sent = await widget.controller.offerTrade(
        widget.trader,
        offered: [
          for (final c in widget.board.cards)
            if (_offered.contains(c.id)) c,
        ],
        asked: [
          for (final c in widget.trader.cards)
            if (_asked.contains(c.id)) c,
        ],
      );
    });
    if (!mounted || sent == null) return;
    Navigator.of(context).pop(sent);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final board = widget.board;
    final name = widget.trader.player.name;
    final text = Theme.of(context).textTheme;
    final yours = {for (final card in board.cards) card.card.id};
    final held = board.inYourOffers;
    final canSend = (_asked.isNotEmpty || _offered.isNotEmpty) && board.tradesLeft > 0;
    return Scaffold(
      appBar: AppBar(title: Text('Trade with $name')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    "Pick $name's cards you'd like, and yours you give in return: up to "
                    '${TradingPost.tradeMaxCards} each way. Pick none on one side for a gift or a request.',
                  ),
                  if (board.tradesLeft == 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      "You've made your ${TradingPost.tradesPerDay} trades for today. Come back tomorrow.",
                      style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text("$name's cards", style: text.titleMedium),
                  const SizedBox(height: 8),
                  _Picker(
                    keyPrefix: 'theirs',
                    cards: widget.trader.cards,
                    picked: _asked,
                    weekOf: c.weekOf,
                    empty: '$name has no cards yet.',
                    // Those you don't have yet.
                    isNew: (card) => !yours.contains(card.card.id),
                    onTap: (card) => _toggle(_asked, card),
                  ),
                  const SizedBox(height: 16),
                  Text('Your cards', style: text.titleMedium),
                  const SizedBox(height: 8),
                  _Picker(
                    keyPrefix: 'yours',
                    cards: board.cards,
                    picked: _offered,
                    weekOf: c.weekOf,
                    empty: 'No cards yet: they come in the Trading Post\'s packs.',
                    // Those in another offer of yours can't go in this one.
                    held: held,
                    onTap: (card) => _toggle(_offered, card),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  TradeOfferScreen.summary(give: _offered.length, get: _asked.length),
                  style: text.labelLarge,
                ),
              ),
              BusyButton(
                onPressed: canSend ? _send : null,
                icon: const Icon(Icons.send_rounded),
                child: const Text('Send offer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cards to pick from, each tile marked once picked.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.keyPrefix,
    required this.cards,
    required this.picked,
    required this.weekOf,
    required this.empty,
    required this.onTap,
    this.held = const {},
    this.isNew,
  });

  final String keyPrefix;
  final List<TradingCard> cards;
  final Set<String> picked;
  final int Function(int day) weekOf;
  final String empty;
  final void Function(TradingCard card) onTap;

  /// Cards that can't be picked: in another offer of yours.
  final Set<String> held;

  /// Cards to mark as new for you.
  final bool Function(TradingCard card)? isNew;

  @override
  Widget build(BuildContext context) {
    if (cards.isEmpty) return Text(empty);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // By album number, so copies sit together.
    final sorted = [...cards]
      ..sort((a, b) => a.season != b.season ? a.season - b.season : a.number - b.number);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final card in sorted)
          switch ((picked.contains(card.id), held.contains(card.id))) {
            (final on, final inOffer) => Opacity(
              key: ValueKey('$keyPrefix-${card.id}'),
              opacity: inOffer ? 0.4 : 1,
              child: InkWell(
                onTap: inOffer ? null : () => onTap(card),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 110,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: on ? scheme.primary : Colors.transparent, width: 3),
                  ),
                  child: Stack(
                    children: [
                      TradingCardTile(card: card, week: weekOf(card.week)),
                      if (on)
                        Positioned(
                          left: 4,
                          top: 4,
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: scheme.primary,
                            semanticLabel: 'Picked',
                          ),
                        ),
                      if (inOffer || (isNew?.call(card) ?? false))
                        Positioned(
                          right: 4,
                          top: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: inOffer ? scheme.surfaceContainerHighest : scheme.tertiary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              inOffer ? 'In an offer' : 'New',
                              style: text.labelSmall?.copyWith(
                                color: inOffer ? scheme.onSurface : scheme.onTertiary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          },
      ],
    );
  }
}
