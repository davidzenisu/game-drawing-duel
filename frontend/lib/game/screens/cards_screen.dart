import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/trading_card_tile.dart';

/// Your Trading Post cards, by week (the newest first), each challenger
/// once with how many of it you have, the rarest first.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.controller});

  final GameSession controller;

  /// [cards] by week, the newest first, each challenger once with its
  /// copies, the rarest and most stars first.
  @visibleForTesting
  static List<(int, List<(TradingCard, int)>)> byWeek(List<TradingCard> cards) {
    final weeks = <int, Map<String, (TradingCard, int)>>{};
    for (final card in cards) {
      final week = weeks.putIfAbsent(card.week, () => {});
      week.update(card.card.id, (held) => (held.$1, held.$2 + 1), ifAbsent: () => (card, 1));
    }
    return [
      for (final week in weeks.keys.toList()..sort((a, b) => b.compareTo(a)))
        (
          week,
          weeks[week]!.values.toList()..sort(
            (a, b) => b.$1.rarity.index != a.$1.rarity.index
                ? b.$1.rarity.index.compareTo(a.$1.rarity.index)
                : b.$1.stars.compareTo(a.$1.stars),
          ),
        ),
    ];
  }

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  List<TradingCard>? _cards;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final cards = await runGameQuery(context, widget.controller.tradingPostCards);
    if (!mounted) return;
    setState(() {
      _cards = cards?.cards ?? _cards;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cards')),
      body: _loading && cards == null
          ? const Center(child: CircularProgressIndicator())
          : cards == null || cards.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No cards yet. Open a pack at the Trading Post every day: its cards show here.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                for (final (week, held) in CardsScreen.byWeek(cards)) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    sliver: SliverToBoxAdapter(
                      child: Text('Week ${widget.controller.weekOf(week)}', style: text.titleMedium),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 170,
                        // Room for titles on two lines and the card's label.
                        mainAxisExtent: 360,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: held.length,
                      itemBuilder: (context, index) => TradingCardTile(
                        card: held[index].$1,
                        week: widget.controller.weekOf(week),
                        copies: held[index].$2,
                      ),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
    );
  }
}
