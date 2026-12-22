import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/themes.dart';
import '../rules/trading_post.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/trading_card_tile.dart';
import 'army_fight_screen.dart';
import 'trade_offer_screen.dart';

/// A crowned hero's call to arms (`docs/concept/trading-post.md`): a slot
/// for each card its army takes, the stars they add up to, the rules and
/// orders it sets, and your cards by theme to fill the slots, with a trade
/// to put up for each wanted card you're missing. Pops with your cards once
/// the army is sent.
class CallToArmsScreen extends StatefulWidget {
  const CallToArmsScreen({
    super.key,
    required this.controller,
    required this.call,
    required this.cards,
  });

  final GameSession controller;
  final CallToArms call;

  /// Your cards.
  final List<TradingCard> cards;

  @override
  State<CallToArmsScreen> createState() => _CallToArmsScreenState();
}

class _CallToArmsScreenState extends State<CallToArmsScreen> {
  /// The army so far: a card per theme.
  final Map<DailyTheme, TradingCard> _army = {};

  CallToArms get _call => widget.call;

  /// Your cards: [CallToArmsScreen.cards], then as trades left them.
  late List<TradingCard> _cards = widget.cards;

  /// Puts up a trade for [wanted], a wanted card you're missing; your
  /// cards load again after.
  Future<void> _trade(WantedCard wanted) async {
    final c = widget.controller;
    final loaded = await runGameQuery(context, () async => (await c.cardAlbum(), await c.trades()));
    if (!mounted || loaded == null) return;
    final (album, board) = loaded;
    final entry = album.where((e) => e.id == wanted.card.id).firstOrNull;
    if (entry == null) return;
    final sent = await Navigator.of(context).push(
      MaterialPageRoute<TradeBoard>(
        builder: (_) => TradeOfferScreen(controller: c, board: board, wanted: entry),
      ),
    );
    if (!mounted || sent == null) return;
    final cards = await runGameQuery(context, widget.controller.tradingPostCards);
    if (!mounted || cards == null) return;
    setState(() {
      _cards = cards.cards;
      // Cards traded away leave the army.
      final ids = {for (final c in _cards) c.id};
      _army.removeWhere((_, card) => !ids.contains(card.id));
    });
  }

  /// Mockup only: hands you an army that answers the call and picks it.
  Future<void> _mockupArmy() async {
    final army = await runGameQuery(context, () => widget.controller.mockupArmy(_call));
    if (!mounted || army == null) return;
    setState(() {
      _cards = [...army, ..._cards];
      _army
        ..clear()
        ..addAll({for (final c in army) c.theme: c});
    });
  }

  List<TradingCard> get _picked => [for (final theme in DailyTheme.values) ?_army[theme]];

  void _toggle(TradingCard card) => setState(() {
    if (_army[card.theme]?.card.id == card.card.id) {
      _army.remove(card.theme);
    } else {
      _army[card.theme] = card;
    }
  });

  Future<void> _send() async {
    final title = '${_call.hero.subject}\'s ${_call.hero.title}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send the army?'),
        content: Text(
          'Its ${_call.size} cards are used up, and $title joins you. You answer this call once.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not yet')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send the army'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final picked = _picked;
    TradingPostCards? sent;
    await runGameAction(
      context,
      () async => sent = await widget.controller.sendArmy(_call, picked),
    );
    if (!mounted || sent == null) return;
    // The army beats the hero, who then comes out of its box.
    await ArmyFightScreen.show(
      context,
      call: _call,
      army: picked,
      hero: sent!.recruited ?? _call.hero,
    );
    if (mounted) Navigator.of(context).pop(sent);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final picked = _picked;
    final army = [for (final c in picked) ArmyCard.of(c)];
    final problems = _call.problems(army);
    final stars = picked.fold(0, (sum, c) => sum + c.stars);
    final owned = _call.owned;
    return Scaffold(
      appBar: AppBar(title: const Text('Call to arms')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Hero(call: _call, week: widget.controller.weekOf(_call.week)),
                  const SizedBox(height: 16),
                  if (owned) ...[
                    const Card(
                      child: ListTile(
                        leading: Icon(Icons.lock_outline_rounded),
                        title: Text('You have this hero'),
                        subtitle: Text(
                          "You have this hero already: its call to arms is for players who don't.",
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // What it asks, to look at.
                    _Rules(call: _call, army: const [], problems: _call.problems(const [])),
                  ] else ...[
                    Text('Your army', style: text.titleMedium),
                    const SizedBox(height: 8),
                    _Slots(call: _call, picked: picked, onRemove: _toggle),
                    const SizedBox(height: 12),
                    _StarBar(stars: stars, target: _call.target),
                    const SizedBox(height: 12),
                    _Rules(call: _call, army: army, problems: problems),
                    for (final wanted in _call.wanted)
                      if (!_cards.any((c) => c.card.id == wanted.card.id && !c.sleeved)) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => _trade(wanted),
                          icon: const Icon(Icons.swap_horiz_rounded),
                          label: Text('Missing ${wanted.card.title}? Put up a trade for it'),
                        ),
                      ],
                    const SizedBox(height: 12),
                    if (widget.controller.isMockup) ...[
                      OutlinedButton.icon(
                        onPressed: _mockupArmy,
                        icon: const Icon(Icons.auto_fix_high_rounded),
                        label: const Text('Mockup: hand me an army'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed: problems.isEmpty ? _send : null,
                      icon: const Icon(Icons.flag_rounded),
                      label: const Text('Send the army'),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Your cards of week ${widget.controller.weekOf(_call.week)}',
                      style: text.titleMedium,
                    ),
                    Text(
                      "Only the hero's own week's cards join its army. Tap a card to add it, one per theme.",
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    _YourCards(
                      cards: [
                        // Sleeved cards stay in their sleeve.
                        for (final c in _cards)
                          if (c.week == _call.week && !c.sleeved) c,
                      ],
                      week: widget.controller.weekOf(_call.week),
                      army: _army,
                      weekOf: widget.controller.weekOf,
                      onTap: _toggle,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The hero calling: its drawing, nameplate, stars and week.
class _Hero extends StatelessWidget {
  const _Hero({required this.call, required this.week});

  final CallToArms call;

  /// Its week's number.
  final int week;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final hero = call.hero;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Standee(card: hero, width: 96),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Nameplate(name: hero.subject, title: hero.title, compact: true),
                  const SizedBox(height: 6),
                  Text('${'★' * call.heroStars} · crowned in week $week', style: text.labelLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Raising an army: ${call.size} cards of week $week, one per theme, and ${hero.title} joins '
                    'whoever assembles it.',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A slot for each card the army takes: the wanted ones first, shown as
/// named silhouettes until you add them, then the others, the first empty
/// one marked with a crown while no boss leads the army.
class _Slots extends StatelessWidget {
  const _Slots({required this.call, required this.picked, required this.onRemove});

  final CallToArms call;
  final List<TradingCard> picked;
  final void Function(TradingCard card) onRemove;

  @override
  Widget build(BuildContext context) {
    final wantedIds = {for (final w in call.wanted) w.card.id};
    final others = [
      for (final c in picked)
        if (!wantedIds.contains(c.card.id)) c,
    ];
    final hasBoss = picked.any((c) => c.role == CardRole.boss);
    final empty = call.size - call.wanted.length - others.length;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        for (final wanted in call.wanted)
          switch (picked.where((c) => c.card.id == wanted.card.id).firstOrNull) {
            final card? => _Filled(card: card, onTap: () => onRemove(card), wanted: true),
            null => _Silhouette(
              icon: Icons.person_search_rounded,
              label: 'Wanted',
              detail: "${wanted.card.subject}'s ${wanted.card.title}\n${wanted.theme.label}",
            ),
          },
        for (final card in others) _Filled(card: card, onTap: () => onRemove(card)),
        for (var i = 0; i < empty; i++)
          i == 0 && !hasBoss
              ? const _Silhouette(
                  icon: Icons.workspace_premium_rounded,
                  label: 'Boss',
                  detail: 'A boss leads it',
                )
              : const _Silhouette(
                  icon: Icons.add_rounded,
                  label: 'Any card',
                  detail: 'Of a theme not taken',
                ),
      ],
    );
  }
}

const _slotWidth = 104.0;
const _slotHeight = 156.0;

class _Silhouette extends StatelessWidget {
  const _Silhouette({required this.icon, required this.label, required this.detail});

  final IconData icon;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      width: _slotWidth,
      height: _slotHeight,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant, width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 32, color: scheme.onSurfaceVariant),
          const SizedBox(height: 4),
          Text(label, style: text.labelLarge, textAlign: TextAlign.center),
          Text(
            detail,
            style: text.labelSmall,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _Filled extends StatelessWidget {
  const _Filled({required this.card, required this.onTap, this.wanted = false});

  final TradingCard card;
  final VoidCallback onTap;
  final bool wanted;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final character = card.card;
    return Tooltip(
      message: 'Remove from the army',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: _slotWidth,
          height: _slotHeight,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cardRarityColor(card.rarity), width: 3),
          ),
          child: Column(
            children: [
              Expanded(
                child: FittedBox(child: Standee(card: character, width: 96)),
              ),
              Text(
                character.title,
                style: text.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
              Text(
                [
                  if (wanted) 'Wanted',
                  if (card.role == CardRole.boss) 'Boss',
                  '${card.stars} ★',
                ].join(' · '),
                style: text.labelSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The army's stars filling up to the call's target.
class _StarBar extends StatelessWidget {
  const _StarBar({required this.stars, required this.target});

  final int stars;
  final int target;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('$stars / $target ★', style: text.titleSmall, textAlign: TextAlign.end),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: target == 0 ? 1 : (stars / target).clamp(0, 1),
            minHeight: 10,
          ),
        ),
      ],
    );
  }
}

/// Every rule of the call, each ticked once the army meets it.
class _Rules extends StatelessWidget {
  const _Rules({required this.call, required this.army, required this.problems});

  final CallToArms call;
  final List<ArmyCard> army;
  final List<String> problems;

  @override
  Widget build(BuildContext context) {
    bool met(String rule) => !problems.contains(rule);
    final wanted = [for (final w in call.wanted) "${w.card.subject}'s ${w.card.title}"];
    return Card(
      child: Column(
        children: [
          _Rule(
            met: met(ArmyRule.size.key) && met(ArmyRule.week.key) && met(ArmyRule.themes.key),
            title: "${call.size} cards of the hero's week, one per theme",
            subtitle: '${army.length} of ${call.size}',
          ),
          _Rule(
            met: met(ArmyRule.stars.key),
            title: 'At least ${call.target} ★ together',
            subtitle: "The cards' stars, as on the cards",
          ),
          _Rule(
            met: met(ArmyRule.boss.key),
            title: 'A boss to lead it',
            subtitle: 'At least one boss card',
          ),
          if (wanted.isNotEmpty)
            _Rule(
              met: met(ArmyRule.wanted.key),
              title: 'Wanted: ${wanted.join(' and ')}',
              subtitle: "The hero's comrades from its week",
            ),
          for (final order in call.orders)
            _Rule(met: order.met(army), title: order.kind.label, subtitle: order.description),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.met, required this.title, required this.subtitle});

  final bool met;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      leading: Icon(
        met ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
        color: met ? scheme.primary : scheme.outline,
        semanticLabel: met ? 'Met' : 'Not met yet',
      ),
      title: Text(title),
      subtitle: Text(subtitle),
    );
  }
}

/// Your cards by theme, each character once (with its copies); the ones
/// in the army marked.
class _YourCards extends StatelessWidget {
  const _YourCards({
    required this.cards,
    required this.week,
    required this.army,
    required this.weekOf,
    required this.onTap,
  });

  /// Your cards of the hero's week, its number [week].
  final List<TradingCard> cards;
  final int week;
  final Map<DailyTheme, TradingCard> army;
  final int Function(int day) weekOf;
  final void Function(TradingCard card) onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final byTheme = <DailyTheme, Map<String, List<TradingCard>>>{};
    for (final card in cards) {
      byTheme.putIfAbsent(card.theme, () => {}).putIfAbsent(card.card.id, () => []).add(card);
    }
    if (cards.isEmpty) {
      return Text('No cards of week $week yet: they come in the Trading Post\'s packs.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final theme in DailyTheme.values)
          if (byTheme[theme] case final characters?) ...[
            const SizedBox(height: 8),
            Text(theme.label, style: text.titleSmall),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final copies
                    in characters.values.toList()
                      ..sort((a, b) => b.first.stars.compareTo(a.first.stars)))
                  switch (army[theme]?.card.id == copies.first.card.id) {
                    final inArmy => InkWell(
                      key: ValueKey('army-card-${copies.first.card.id}'),
                      onTap: () => onTap(copies.first),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: 140,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: inArmy ? scheme.primary : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: Stack(
                          children: [
                            TradingCardTile(
                              card: copies.first,
                              week: weekOf(copies.first.week),
                              copies: copies.length,
                            ),
                            if (inArmy)
                              Positioned(
                                left: 4,
                                top: 4,
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  color: scheme.primary,
                                  semanticLabel: 'In the army',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  },
              ],
            ),
          ],
      ],
    );
  }
}
