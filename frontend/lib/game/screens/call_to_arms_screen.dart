import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/themes.dart';
import '../rules/trading_post.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/army_card_tile.dart';
import '../widgets/trading_card_tile.dart';
import 'army_fight_screen.dart';
import 'find_army_cards_sheet.dart';
import 'trade_offer_screen.dart';
import 'trades_screen.dart';

/// A crowned hero's call to arms (`docs/concept/trading-post.md`): a slot
/// for each card its army takes, tapped to pick one of your cards for it
/// ([_SlotSheet]), the stars they add up to, and the rules and orders it
/// sets. The wanted cards you have are in from the start, with a trade to put
/// up for each one you're missing; and for an order not met yet, the cards
/// that help meet it ([FindArmyCardsSheet]). Pops with your cards once the army is
/// sent.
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

  /// Your cards an army can take: [CallToArmsScreen.cards], then as trades
  /// left them, without the sleeved ones, which stay in their sleeve.
  late List<TradingCard> _cards = _unsleeved(widget.cards);

  static List<TradingCard> _unsleeved(List<TradingCard> cards) => [
    for (final c in cards)
      if (!c.sleeved) c,
  ];

  /// Your cards up in your open trades, by id: sending one cancels its trade.
  Set<String> _upForTrade = const {};

  /// The trades, null until they're loaded.
  TradeBoard? _board;

  /// The cards an army could take that you don't have (or only sleeved), to trade for, loaded
  /// ahead with the screen and kept for every order; null until then.
  /// [_failed] when the last load didn't work.
  final ValueNotifier<List<AlbumEntry>?> _missing = ValueNotifier(null);
  final ValueNotifier<bool> _failed = ValueNotifier(false);
  Future<void>? _loading;
  DateTime? _loadedAt;

  /// How long they're kept before looking for cards loads them again.
  static const _tradesKept = Duration(minutes: 1);

  @override
  void initState() {
    super.initState();
    _fixArmy();
    if (!_call.owned) {
      // After the first frame, so errors can show in the scaffold.
      WidgetsBinding.instance.addPostFrameCallback((_) => runGameQuery(context, _loadTrades));
    }
  }

  @override
  void dispose() {
    _missing.dispose();
    _failed.dispose();
    super.dispose();
  }

  /// Loads the trades with your cards, and the cards you could trade for, at
  /// the same time; once, however many wait for them.
  Future<void> _loadTrades() => _loading ??= _fetchTrades().whenComplete(() => _loading = null);

  Future<void> _fetchTrades() async {
    final c = widget.controller;
    _failed.value = false;
    try {
      // Its error counts once it's waited for.
      final missing = c.missingCards(_call)..ignore();
      final board = await c.trades();
      if (!mounted) return;
      setState(() => _useBoard(board));
      final cards = await missing;
      if (!mounted) return;
      _loadedAt = DateTime.now();
      _missing.value = cards;
    } catch (_) {
      if (mounted) _failed.value = true;
      rethrow;
    }
  }

  /// Loads them again quietly: what's shown stays until then.
  void _refreshTrades() => _loadTrades().ignore();

  void _useBoard(TradeBoard board) {
    _board = board;
    _cards = _unsleeved(board.cards);
    _upForTrade = board.upForTrade;
    _fixArmy();
  }

  /// Your copy of the challenger [id] to send: one that isn't up for trade
  /// if you have one. Null without any.
  TradingCard? _copyOf(String id) {
    final copies = _cards.where((c) => c.card.id == id);
    return copies.where((c) => !_upForTrade.contains(c.id)).firstOrNull ?? copies.firstOrNull;
  }

  /// Puts the wanted cards you have in the army, which can't go without
  /// them, and takes out the cards you don't have any more.
  void _fixArmy() {
    final picked = [
      for (final card in _army.values) ?_copyOf(card.card.id),
      for (final wanted in _call.wanted) ?_copyOf(wanted.card.id),
    ];
    _army
      ..clear()
      ..addAll({for (final card in picked) card.theme: card});
  }

  /// Puts up a trade for [wanted], a wanted card you're missing; your
  /// cards load again after.
  Future<void> _trade(WantedCard wanted) async {
    if (_missing.value == null) {
      await runGameQuery(context, _loadTrades);
      if (!mounted) return;
    }
    final entry = _missing.value?.where((e) => e.id == wanted.card.id).firstOrNull;
    if (entry != null) await _offer(entry);
  }

  /// Picks the card you give for [entry].
  Future<void> _offer(AlbumEntry entry) async {
    final c = widget.controller;
    final board = _board;
    if (board == null) return;
    final sent = await Navigator.of(context).push(
      MaterialPageRoute<TradeBoard>(
        builder: (_) => TradeOfferScreen(
          controller: c,
          board: board,
          wanted: entry,
          calledFor: {for (final w in _call.wanted) w.card.id},
        ),
      ),
    );
    if (!mounted || sent == null) return;
    // Cards traded away leave the army.
    setState(() => _useBoard(sent));
  }

  /// The army's cards that stay when [theme]'s card joins it, taking the
  /// place of the one of its theme, and of [swaps].
  List<TradingCard> _staying(DailyTheme theme, {TradingCard? swaps}) => [
    for (final c in _army.values)
      if (c.theme != theme && c.theme != swaps?.theme) c,
  ];

  /// What [card] brings to the call's orders.
  List<String> _tagsOf(TradingCard card, {TradingCard? swaps}) {
    final others = [for (final c in _staying(card.theme, swaps: swaps)) ArmyCard.of(c)];
    return [for (final o in _call.orders) ?o.tagOf(ArmyCard.of(card), others: others)];
  }

  /// Why [card] can't join the army as it is, or null: no slot is left, or
  /// only the boss's.
  String? _blocked(TradingCard card) {
    final wanted = {for (final w in _call.wanted) w.card.id};
    final after = [..._staying(card.theme), card];
    final left =
        _call.size - wanted.length - after.where((c) => !wanted.contains(c.card.id)).length;
    if (left < 0) return 'No slot left';
    if (left == 0 && !after.any((c) => c.role == CardRole.boss)) {
      return "Would take the boss's slot";
    }
    return null;
  }

  /// Opens the cards that help meet [order]: yours to put in the army, the
  /// others to trade for, once they're loaded.
  Future<void> _find(ArmyOrder order) async {
    final loadedAt = _loadedAt;
    if (loadedAt == null || DateTime.now().difference(loadedAt) > _tradesKept) _refreshTrades();
    final week = widget.controller.weekOf(_call.week);
    final picked = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListenableBuilder(
        listenable: Listenable.merge([_missing, _failed]),
        builder: (context, _) => FindArmyCardsSheet(
          title: order.kind.label,
          text: order.description(heroPlayer: _call.hero.subject, week: week),
          week: week,
          yours: _helping(
            order,
            // Each of yours once, the copy it would send.
            [
              for (final id in {for (final c in _cards) c.card.id}) _copyOf(id)!,
            ],
            ArmyCard.of,
            (c) => c.theme,
          ),
          missing: switch (_missing.value) {
            final cards? => _helping(
              order,
              [
                for (final e in cards)
                  if (_copyOf(e.id) == null) e,
              ],
              ArmyCard.ofEntry,
              (e) => e.theme!,
            ),
            null => null,
          },
          failed: _failed.value,
          wanted: {for (final w in _call.wanted) w.card.id},
          board: _board,
          copiesOf: _copiesOf,
          isUp: (card) => _upForTrade.contains(card.id),
          replaces: (theme) => _army[theme]?.card.title,
          blocked: _blocked,
          onPick: (card) => Navigator.pop(context, () => setState(() => _army[card.theme] = card)),
          onOffer: (entry) => Navigator.pop(context, () => _offer(entry)),
          onTrades: () => Navigator.pop(context, _openTrades),
          onRetry: _refreshTrades,
        ),
      ),
    );
    if (mounted) picked?.call();
  }

  /// The ones of [cards] that could join the army and help meet [order],
  /// those of a free theme first, then the most stars.
  List<T> _helping<T>(
    ArmyOrder order,
    List<T> cards,
    ArmyCard Function(T card) asArmy,
    DailyTheme Function(T card) themeOf,
  ) {
    final army = [for (final c in _army.values) ArmyCard.of(c)];
    final wanted = {for (final w in _call.wanted) w.card.id};
    final wantedThemes = {for (final w in _call.wanted) w.theme};
    bool helps(T card) {
      final c = asArmy(card);
      return c.week == _call.week &&
          // A wanted card takes its theme, so of those only itself, missing.
          (!wantedThemes.contains(themeOf(card)) || wanted.contains(c.id)) &&
          !army.any((a) => a.id == c.id) &&
          order.helpedBy(
            c,
            others: [for (final other in _staying(themeOf(card))) ArmyCard.of(other)],
            army: army,
          );
    }

    return cards.where(helps).toList()..sort((a, b) {
      final (takenA, takenB) = (_army.containsKey(themeOf(a)), _army.containsKey(themeOf(b)));
      if (takenA != takenB) return takenA ? 1 : -1;
      return asArmy(b).stars.compareTo(asArmy(a).stars);
    });
  }

  int _copiesOf(TradingCard card) => _cards.where((c) => c.card.id == card.card.id).length;

  /// The open trades, one of which gives a card found; your cards load
  /// again after.
  Future<void> _openTrades() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => TradesScreen(controller: widget.controller)));
    if (mounted) await runGameQuery(context, _loadTrades);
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

  /// Your cards of the hero's week that fit a slot, a copy of each, the
  /// strongest first: of the themes not taken yet (the wanted cards take
  /// theirs, missing or not), or of the theme of the card it [swaps]. The
  /// boss's slot ([bossOnly]) takes a boss of any theme but the wanted
  /// cards': it takes the place of the card of its theme, else that card
  /// could leave no boss to pick.
  List<TradingCard> _fitting({bool bossOnly = false, TradingCard? swaps}) {
    final taken = {
      if (!bossOnly)
        for (final theme in _army.keys)
          if (theme != swaps?.theme) theme,
      for (final wanted in _call.wanted) wanted.theme,
    };
    final ids = {
      for (final c in _cards)
        if (c.week == _call.week &&
            !taken.contains(c.theme) &&
            c.card.id != swaps?.card.id &&
            (!bossOnly || c.role == CardRole.boss))
          c.card.id,
    };
    return [for (final id in ids) _copyOf(id)!]..sort((a, b) => b.stars.compareTo(a.stars));
  }

  /// Opens a slot's sheet, then does what was picked in it.
  Future<void> _openSlot({
    required String title,
    required String text,
    List<TradingCard> cards = const [],
    TradingCard? swaps,
    bool bossOnly = false,
    List<Widget> Function(BuildContext context)? actions,
  }) async {
    final picked = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => _SlotSheet(
        title: title,
        text: text,
        cards: cards,
        copiesOf: _copiesOf,
        weekOf: widget.controller.weekOf,
        isUp: (card) => _upForTrade.contains(card.id),
        replaces: (card) => swaps == null ? _army[card.theme]?.card.title : null,
        tagsOf: (card) => _tagsOf(card, swaps: swaps),
        canPick: (card) => !bossOnly || card.role == CardRole.boss,
        onPick: (card) => Navigator.pop(
          context,
          () => setState(() {
            if (swaps != null) _army.remove(swaps.theme);
            _army[card.theme] = card;
          }),
        ),
        actions: actions?.call(context) ?? const [],
      ),
    );
    if (mounted) picked?.call();
  }

  /// Whether a copy of the challenger [id] is in a sleeve of yours.
  bool _sleeved(String id) =>
      (_board?.cards ?? widget.cards).any((c) => c.sleeved && c.card.id == id);

  void _openWanted(WantedCard wanted) {
    final card = _copyOf(wanted.card.id);
    final name = "${wanted.card.subject}'s ${wanted.card.title}";
    _openSlot(
      title: 'Wanted: $name',
      text: card == null
          ? '${_sleeved(wanted.card.id) ? 'Your only copy of this card is sleeved' : "You don't have this card"} '
                "(${wanted.theme.label}), and the army can't be sent without it."
          : "It's in your army: the call can't be answered without it.",
      actions: card != null
          ? null
          : (context) => [
              FilledButton.icon(
                onPressed: () => Navigator.pop(context, () => _trade(wanted)),
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Put up a trade for it'),
              ),
            ],
    );
  }

  void _openEmpty({required bool boss}) {
    final cards = _fitting(bossOnly: boss);
    final week = widget.controller.weekOf(_call.week);
    _openSlot(
      title: boss ? 'Pick a boss' : 'Pick a card',
      text: cards.isNotEmpty
          ? boss
                ? 'Your bosses of week $week. One of a theme already taken replaces its card.'
                : 'Your cards of week $week, of the themes not taken yet.'
          : !_cards.any((c) => c.week == _call.week)
          ? "No cards of week $week yet: they come in the Trading Post's packs."
          : boss
          ? "You have no boss of week $week that can join: the wanted cards' themes are taken."
          : 'You have no card of week $week of a theme not taken yet.',
      cards: cards,
    );
  }

  void _openFilled(TradingCard card) {
    final cards = _fitting(swaps: card);
    // With no slot free but the missing wanted cards', the only boss's place
    // is kept for a boss: with another card there, the army couldn't be sent.
    final wanted = {for (final w in _call.wanted) w.card.id};
    final others = _army.values.where((c) => !wanted.contains(c.card.id)).length;
    final bossOnly =
        others == _call.size - wanted.length &&
        card.role == CardRole.boss &&
        _army.values.where((c) => c.role == CardRole.boss).length == 1;
    _openSlot(
      title: "${card.card.subject}'s ${card.card.title}",
      text: cards.isEmpty
          ? 'You have no other card for this slot.'
          : 'Swap it for a card of its theme (${card.theme.label}), or of one not taken yet.'
                "${bossOnly ? " It's the army's only boss, so only another boss can take its place." : ''}",
      cards: cards,
      swaps: card,
      bossOnly: bossOnly,
      actions: (context) => [
        OutlinedButton.icon(
          onPressed: () => Navigator.pop(context, () => setState(() => _army.remove(card.theme))),
          icon: const Icon(Icons.remove_circle_outline_rounded),
          label: const Text('Remove'),
        ),
      ],
    );
  }

  /// What sending the army does to your trades, or null.
  String? get _cancels {
    final up = [
      for (final c in _picked)
        if (_upForTrade.contains(c.id)) c.card.title,
    ];
    return switch (up) {
      [] => null,
      [final one] => '$one is up for trade: sending the army cancels that trade.',
      _ => '${up.join(' and ')} are up for trade: sending the army cancels those trades.',
    };
  }

  Future<void> _send() async {
    final title = '${_call.hero.subject}\'s ${_call.hero.title}';
    final cancels = _cancels;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send the army?'),
        content: Text(
          'Its ${_call.size} cards are used up, and $title joins you. You answer this call once.'
          '${cancels == null ? '' : '\n\n$cancels'}',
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
                    _Rules(
                      call: _call,
                      week: widget.controller.weekOf(_call.week),
                      picked: const [],
                      problems: _call.problems(const []),
                    ),
                  ] else ...[
                    Text('Your army', style: text.titleMedium),
                    const SizedBox(height: 8),
                    _Slots(
                      call: _call,
                      picked: picked,
                      onWanted: _openWanted,
                      onEmpty: _openEmpty,
                      onFilled: _openFilled,
                    ),
                    const SizedBox(height: 12),
                    _StarBar(stars: stars, target: _call.target),
                    const SizedBox(height: 12),
                    _Rules(
                      call: _call,
                      week: widget.controller.weekOf(_call.week),
                      picked: picked,
                      problems: problems,
                      onFind: _find,
                    ),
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
                    if (_cancels case final cancels?) ...[
                      Row(
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(cancels, style: text.bodySmall)),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      onPressed: problems.isEmpty ? _send : null,
                      icon: const Icon(Icons.flag_rounded),
                      label: const Text('Send the army'),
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

/// A slot for each card the army takes, each opening its sheet: the wanted
/// ones first, shown as named silhouettes while you miss them, then the
/// others, the first empty one marked with a crown while no boss leads the
/// army.
class _Slots extends StatelessWidget {
  const _Slots({
    required this.call,
    required this.picked,
    required this.onWanted,
    required this.onEmpty,
    required this.onFilled,
  });

  final CallToArms call;
  final List<TradingCard> picked;
  final void Function(WantedCard wanted) onWanted;
  final void Function({required bool boss}) onEmpty;
  final void Function(TradingCard card) onFilled;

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
            final card? => _Filled(card: card, onTap: () => onWanted(wanted), wanted: true),
            null => _Silhouette(
              icon: Icons.person_search_rounded,
              label: 'Wanted',
              detail: "${wanted.card.subject}'s ${wanted.card.title}\n${wanted.theme.label}",
              missing: true,
              onTap: () => onWanted(wanted),
            ),
          },
        for (final card in others) _Filled(card: card, onTap: () => onFilled(card)),
        for (var i = 0; i < empty; i++)
          i == 0 && !hasBoss
              ? _Silhouette(
                  icon: Icons.workspace_premium_rounded,
                  label: 'Boss',
                  detail: 'A boss leads it',
                  onTap: () => onEmpty(boss: true),
                )
              : _Silhouette(
                  icon: Icons.add_rounded,
                  label: 'Any card',
                  detail: 'Of a theme not taken',
                  onTap: () => onEmpty(boss: false),
                ),
      ],
    );
  }
}

const _slotWidth = 104.0;
const _slotHeight = 168.0;

/// A slot's box, tapped to open its sheet.
class _Slot extends StatelessWidget {
  const _Slot({required this.border, required this.onTap, required this.child, this.color});

  final BorderSide border;
  final Color? color;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _slotWidth,
    height: _slotHeight,
    child: Semantics(
      button: true,
      child: Material(
        color: color ?? Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: border),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(8), child: child),
        ),
      ),
    ),
  );
}

class _Silhouette extends StatelessWidget {
  const _Silhouette({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.missing = false,
  });

  final IconData icon;
  final String label;
  final String detail;
  final VoidCallback onTap;

  /// A wanted card you don't have.
  final bool missing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return _Slot(
      color: scheme.surfaceContainerHighest,
      border: BorderSide(color: missing ? scheme.error : scheme.outlineVariant, width: 2),
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: missing ? 24 : 32, color: scheme.onSurfaceVariant),
          const SizedBox(height: 4),
          Text(label, style: text.labelLarge, textAlign: TextAlign.center),
          Flexible(
            child: Text(
              detail,
              style: text.labelSmall,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (missing)
            Text(
              "You don't have this card",
              style: text.labelSmall?.copyWith(color: scheme.error, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
              maxLines: 2,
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
    return _Slot(
      border: BorderSide(color: cardRarityColor(card.rarity), width: 3),
      onTap: onTap,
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

/// Every rule of the call, each ticked once the army meets it, the orders
/// with how far it got.
class _Rules extends StatelessWidget {
  const _Rules({
    required this.call,
    required this.week,
    required this.picked,
    required this.problems,
    this.onFind,
  });

  final CallToArms call;

  /// Its week's number.
  final int week;
  final List<TradingCard> picked;
  final List<String> problems;

  /// Finds the cards that help meet an order; null for rules only to look
  /// at, without the army's progress.
  final void Function(ArmyOrder order)? onFind;

  /// How far the army got with [order], or the card that meets it.
  String? _progress(ArmyOrder order, List<ArmyCard> army) {
    if (onFind == null) return null;
    if (order.progress(army) case final progress?) return progress;
    final by = picked.where((c) => order.metBy(ArmyCard.of(c))).firstOrNull;
    return by == null ? null : "Met by ${by.card.subject}'s ${by.card.title}";
  }

  @override
  Widget build(BuildContext context) {
    final army = [for (final c in picked) ArmyCard.of(c)];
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
            _Rule(
              met: order.met(army),
              title: order.kind.label,
              subtitle: order.description(heroPlayer: call.hero.subject, week: week),
              progress: _progress(order, army),
              action: switch (onFind) {
                final onFind? when !order.met(army) => TextButton.icon(
                  key: ValueKey('find-${order.kind.key}'),
                  onPressed: () => onFind(order),
                  style: TextButton.styleFrom(padding: const EdgeInsets.only(right: 12)),
                  icon: const Icon(Icons.search_rounded, size: 18),
                  label: const Text('Find cards'),
                ),
                _ => null,
              },
            ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({
    required this.met,
    required this.title,
    required this.subtitle,
    this.progress,
    this.action,
  });

  final bool met;
  final String title;
  final String subtitle;
  final String? progress;
  final Widget? action;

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
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(subtitle),
          if (progress case final progress?)
            Text(
              progress,
              style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700),
            ),
          ?action,
        ],
      ),
    );
  }
}

/// A slot's sheet: your cards that fit it, each challenger once with its
/// copies and theme, tapped to pick it, and what else the slot can do. Pops
/// with what to do then.
class _SlotSheet extends StatelessWidget {
  const _SlotSheet({
    required this.title,
    required this.text,
    required this.cards,
    required this.copiesOf,
    required this.weekOf,
    required this.isUp,
    required this.replaces,
    required this.tagsOf,
    required this.canPick,
    required this.onPick,
    required this.actions,
  });

  final String title;
  final String text;
  final List<TradingCard> cards;
  final int Function(TradingCard card) copiesOf;
  final int Function(int day) weekOf;

  /// Whether the copy it would send is up in one of your trades.
  final bool Function(TradingCard card) isUp;

  /// The title of the card it takes the place of, if any.
  final String? Function(TradingCard card) replaces;

  /// What it brings to the call's orders.
  final List<String> Function(TradingCard card) tagsOf;

  /// Whether it can be picked, else it's greyed out.
  final bool Function(TradingCard card) canPick;
  final void Function(TradingCard card) onPick;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: styles.titleMedium),
          const SizedBox(height: 4),
          Text(text, style: styles.bodyMedium),
          for (final action in actions) ...[const SizedBox(height: 12), action],
          if (cards.isNotEmpty)
            Flexible(
              child: SingleChildScrollView(
                // Room for the counts, which stick out of the cards.
                padding: const EdgeInsets.only(top: 16),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 16,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final card in cards)
                      ArmyCardTile(
                        key: ValueKey('army-card-${card.card.id}'),
                        onTap: canPick(card) ? () => onPick(card) : null,
                        tags: tagsOf(card),
                        notes: [
                          card.theme.label,
                          if (isUp(card)) 'Up for trade',
                          if (replaces(card) case final title?) 'Replaces $title',
                        ],
                        child: TradingCardTile(
                          card: card,
                          week: weekOf(card.week),
                          copies: copiesOf(card),
                        ),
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
