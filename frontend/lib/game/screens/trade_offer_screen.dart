import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/trading_card_tile.dart';
import 'cards_screen.dart';

/// Putting up a trade: the card you want ([wanted], picked in the album),
/// and one of your cards to give for it, one for one. Each of yours shows how
/// many of the players who have the wanted one don't have it yet. Pops with
/// the trades once it's up.
class TradeOfferScreen extends StatefulWidget {
  const TradeOfferScreen({
    super.key,
    required this.controller,
    required this.board,
    required this.wanted,
    this.calledFor = const {},
  });

  final GameSession controller;
  final TradeBoard board;
  final AlbumEntry wanted;

  /// The challengers a call to arms wants, when it's opened from one: yours
  /// are tagged, so you don't give them away by mistake.
  final Set<String> calledFor;

  /// The widest one of your cards gets in the grid.
  static const maxTileWidth = 170.0;

  @override
  State<TradeOfferScreen> createState() => _TradeOfferScreenState();
}

class _TradeOfferScreenState extends State<TradeOfferScreen> {
  TradingCard? _given;

  /// Who needs your cards; null until it's loaded.
  TradeNeeds? _needs;

  @override
  void initState() {
    super.initState();
    _loadNeeds();
  }

  Future<void> _loadNeeds() async {
    try {
      final needs = await widget.controller.tradeNeeds(widget.wanted);
      if (mounted) setState(() => _needs = needs);
    } catch (_) {
      // Only a hint: without it, your cards can still be put up.
    }
  }

  Future<void> _send(TradingCard given) async {
    TradeBoard? sent;
    await runGameAction(context, () async {
      sent = await widget.controller.offerTrade(given, widget.wanted);
    });
    if (!mounted || sent == null) return;
    Navigator.of(context).pop(sent);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final board = widget.board;
    final wanted = widget.wanted;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final up = board.upForTrade;
    // Each challenger once with its copies, by album number; not the card
    // you want.
    final byId = <String, List<TradingCard>>{};
    for (final card in board.cards) {
      if (card.card.id != wanted.id) byId.putIfAbsent(card.card.id, () => []).add(card);
    }
    final cards = byId.values.toList()
      ..sort(
        (a, b) => a.first.season != b.first.season
            ? a.first.season - b.first.season
            : a.first.number - b.first.number,
      );
    final given = _given;
    final needs = _needs;
    // As the needs count them, so the two agree.
    final holders = needs?.holders ?? wanted.holders;
    return Scaffold(
      appBar: AppBar(title: const Text('Give a card for it')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          final summary = _Summary(
            wanted: wanted,
            given: given,
            copies: given == null ? null : board.copiesOf(given.card.id),
            // Nobody else may have it, but one up in an open trade.
            availability: switch (board.giving(wanted.id)) {
              final trade? when holders == 0 => trade.givesText,
              _ => holders == null ? null : AlbumEntry.textOfHolders(holders),
            },
            need: given == null ? null : needs?.textOf(given.card.id),
            weekOf: c.weekOf,
            vertical: wide,
          );
          final grid = CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    cards.isEmpty
                        ? 'No cards to give yet: they come in the Trading Post\'s packs.'
                        : 'Your cards: pick the one you give.',
                    style: text.titleMedium,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                sliver: SliverGrid.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: TradeOfferScreen.maxTileWidth,
                    childAspectRatio: 0.68,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: cards.length,
                  itemBuilder: (context, i) {
                    final copies = cards[i];
                    final upCount = copies.where((c) => up.contains(c.id)).length;
                    // Give a copy that isn't up in another trade, nor sleeved.
                    final free = copies.where((c) => !up.contains(c.id) && !c.sleeved);
                    final card = free.firstOrNull ?? copies.first;
                    final tag = [
                      if (widget.calledFor.contains(card.card.id)) 'Wanted',
                      if (free.isNotEmpty && upCount > 0)
                        '$upCount up for trade'
                      else if (free.isEmpty)
                        upCount > 0 ? 'Up for trade' : 'Sleeved',
                    ].join(' · ');
                    final picked = given?.id == card.id;
                    final need = needs?.shortOf(card.card.id);
                    return Opacity(
                      key: ValueKey('yours-${card.card.id}'),
                      opacity: free.isEmpty ? 0.4 : 1,
                      child: InkWell(
                        onTap: free.isEmpty
                            ? null
                            : () => setState(() => _given = picked ? null : card),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: picked ? scheme.primary : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          padding: const EdgeInsets.all(2),
                          child: Stack(
                            children: [
                              Center(
                                child: TradingCardTile(
                                  card: card,
                                  week: c.weekOf(card.week),
                                  copies: copies.length,
                                ),
                              ),
                              if (picked)
                                Positioned(
                                  left: -2,
                                  top: -2,
                                  child: Icon(
                                    Icons.check_circle_rounded,
                                    color: scheme.primary,
                                    semanticLabel: 'Picked',
                                  ),
                                ),
                              if (tag.isNotEmpty || need != null)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  // Over the drawing, clear of the number and stars.
                                  bottom: 48,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: [
                                      if (tag.isNotEmpty)
                                        _Tag(child: Text(tag, style: text.labelSmall)),
                                      if (need != null)
                                        _Need(need, label: needs!.textOf(card.card.id)!),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
          return wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 320, child: summary),
                    const VerticalDivider(width: 1),
                    Expanded(child: grid),
                  ],
                )
              : Column(
                  children: [
                    summary,
                    const Divider(height: 1),
                    Expanded(child: grid),
                  ],
                );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  board.tradesLeft == 0
                      ? "You've made your ${TradingPost.tradesPerDay} trades for today."
                      : 'Open to everyone for ${TradingPost.tradeHours} hours.',
                  style: text.bodyMedium,
                ),
              ),
              BusyButton(
                onPressed: given == null || board.tradesLeft == 0 ? null : () => _send(given),
                icon: const Icon(Icons.storefront_rounded),
                child: const Text('Put up trade'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A note over the drawing of one of your cards.
class _Tag extends StatelessWidget {
  const _Tag({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );
}

/// How many of the players who have the wanted card need yours, in short
/// ("1/2"); [label] says it in full to screen readers.
class _Need extends StatelessWidget {
  const _Need(this.text, {required this.label});

  final String text;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: _Tag(
      key: const ValueKey('tile-need'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.person_add_alt_1_rounded, size: 14),
          const SizedBox(width: 4),
          Text(text, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    ),
  );
}

/// The trade so far: the card you give for the card you want.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.wanted,
    required this.given,
    required this.copies,
    required this.availability,
    required this.need,
    required this.weekOf,
    required this.vertical,
  });

  final AlbumEntry wanted;
  final TradingCard? given;

  /// How many of [given] you have.
  final int? copies;

  /// How many players have [wanted] to trade, when known.
  final String? availability;

  /// How many of those don't have [given], when known.
  final String? need;
  final int Function(int day) weekOf;

  /// Stacked, in a side panel, rather than side by side.
  final bool vertical;

  static const _cardHeight = 190.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget side(String label, Widget card, {String? note, String noteKey = ''}) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: text.labelLarge),
        const SizedBox(height: 6),
        SizedBox(width: 130, height: _cardHeight, child: card),
        if (note != null) ...[
          const SizedBox(height: 6),
          SizedBox(
            width: 130,
            child: Text(
              note,
              key: ValueKey(noteKey),
              style: text.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ],
    );
    final arrow = Icon(
      vertical ? Icons.swap_vert_rounded : Icons.swap_horiz_rounded,
      size: 32,
      color: scheme.primary,
    );
    final children = [
      side(
        'You give',
        switch (given) {
          final card? => Center(
            child: TradingCardTile(card: card, week: weekOf(card.week), copies: copies),
          ),
          null => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outline, width: 1.5),
            ),
            child: Center(
              child: Text('Pick a card below', style: text.bodySmall, textAlign: TextAlign.center),
            ),
          ),
        },
        note: need,
        noteKey: 'given-need',
      ),
      Padding(
        padding: const EdgeInsets.all(12),
        // Beside the cards, whatever's below them.
        child: vertical ? arrow : SizedBox(height: _cardHeight, child: arrow),
      ),
      side(
        'You want',
        AlbumTile(entry: wanted, week: weekOf(wanted.week)),
        note: availability,
        noteKey: 'wanted-availability',
      ),
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: vertical
          ? Center(
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: children),
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
    );
  }
}
