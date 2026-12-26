import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/trading_post.dart';
import '../widgets/game_action.dart';
import '../widgets/session_builder.dart';
import '../widgets/booster_pack.dart';
import '../widgets/card_art.dart';
import '../widgets/corner_badge.dart';
import '../widgets/trading_card_tile.dart';
import 'call_to_arms_screen.dart';
import 'cards_screen.dart';
import 'pack_reveal_screen.dart';
import 'trades_screen.dart';
import '../tutorials.dart';
import '../widgets/tutorial_dialog.dart';

/// The Trading Post (`docs/concept/trading-post.md`): the free packs of
/// cards waiting for you, and the way to your cards, to trades with other
/// players and to the calls to arms.
class TradingPostScreen extends StatefulWidget {
  const TradingPostScreen({super.key, required this.controller});

  final GameSession controller;

  /// The week whose cards the pack holds: "Week 3's cards · more stars, less often".
  static String packWeekText(int week) => "Week $week's cards · more stars, less often";

  /// The trades tile's subtitle: the trades you can accept.
  static String tradesText(int offers) => switch (offers) {
    0 => 'Trade cards with the other players, one for one',
    1 => '1 trade you can accept',
    final n => '$n trades you can accept',
  };

  /// The packs waiting: "Today's pack" while there's one at most, else
  /// "3 packs waiting"; "A medal pack" when that's the only one.
  static String packsTitle(int packs, {int medalPacks = 0}) => packs > 1
      ? '$packs packs waiting'
      : packs == 1 && medalPacks == 1
      ? 'A medal pack'
      : "Today's pack";

  /// Without a pack waiting: when the next one comes. Before the first
  /// week with cards reached it, that's the day it does, [firstCardsOn] ([GameSession.dayLabel]), if
  /// it's known yet.
  static String noPacksText({required bool cardsCame, String? firstCardsOn}) => cardsCame
      ? 'Opened. Come back tomorrow for the next one.'
      : firstCardsOn == null
      ? 'No cards have reached the Trading Post yet.'
      : 'No cards have reached the Trading Post yet: the first ones come on $firstCardsOn.';

  /// How long the daily pack waiting at [index] (oldest first) of
  /// [dailyPacks] has left: packs open oldest first, so the ones waiting are
  /// the last [dailyPacks] days', today's the newest, and each goes away at
  /// the end of its [TradingPost.packsKept]th day. Today ends at [dayEndsAt],
  /// else at midnight UTC.
  static Duration packTimeLeft({
    required int index,
    required int dailyPacks,
    required DateTime now,
    DateTime? dayEndsAt,
  }) {
    final utc = now.toUtc();
    final todayEnds = dayEndsAt ?? DateTime.utc(utc.year, utc.month, utc.day + 1);
    return todayEnds
        .add(Duration(days: TradingPost.packsKept - dailyPacks + index))
        .difference(now);
  }

  /// A waiting pack's time left, under it: "4d", or "7h" in its last day.
  static String packTimeLeftText(Duration left) =>
      left.inHours >= 24 ? '${left.inDays}d' : '${left.inHours.clamp(1, 23)}h';

  /// [packTimeLeftText]'s in words, for its tooltip: "Expires in 4 days".
  static String packTimeLeftTooltip(Duration left) => switch (left.inHours) {
    >= 48 => 'Expires in ${left.inDays} days',
    >= 24 => 'Expires in 1 day',
    1 => 'Expires in 1 hour',
    < 1 => 'Expires within the hour',
    final hours => 'Expires in $hours hours',
  };

  /// A call of a hero you have: greyed out, no army can be sent for it.
  static const ownedText = 'You have this hero';

  /// When the next week's calls to arms start: its cards are out, its heroes
  /// call a week later, on [day] ([GameSession.dayLabel]).
  static String nextCallsText(int week, String day) =>
      'The calls to arms for week $week start on $day.';

  /// The packs' text: the daily ones while any waits, then the medal packs.
  static String packsText(int packs, {int medalPacks = 0}) => [
    if (packs > medalPacks)
      '${TradingPost.packSize} cards from the newest week that reached the Trading Post, free '
          'every day. A pack waits ${TradingPost.packsKept} days to be opened.',
    if (medalPacks > 0)
      medalPacks == 1
          ? 'A medal pack for earning all three medals of a campaign stage, one pack per stage: '
                "${TradingPost.packSize} of its world's cards, waiting until opened."
          : '$medalPacks medal packs, one per campaign stage you earned all three medals of: '
                "${TradingPost.packSize} of its world's cards each, waiting until opened.",
  ].join(' ');

  @override
  State<TradingPostScreen> createState() => _TradingPostScreenState();
}

class _TradingPostScreenState extends State<TradingPostScreen> {
  TradingPostCards? _cards;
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
      _cards = cards ?? _cards;
      _loading = false;
    });
  }

  Future<void> _trades() async {
    await showTutorialOnce(context, widget.controller, Tutorial.trading);
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => TradesScreen(controller: widget.controller)));
    // Your cards changed with the trades you made.
    if (mounted) await _load();
  }

  Future<void> _answer(CallToArms call, List<TradingCard> cards) async {
    await showTutorialOnce(context, widget.controller, Tutorial.callsToArms);
    if (!mounted) return;
    final sent = await Navigator.of(context).push(
      MaterialPageRoute<TradingPostCards>(
        builder: (_) => CallToArmsScreen(controller: widget.controller, call: call, cards: cards),
      ),
    );
    if (!mounted || sent == null) return;
    setState(() => _cards = sent);
  }

  /// Opens today's pack, ripping it open full screen (`PackRevealScreen`).
  Future<void> _openPack() async {
    final c = widget.controller;
    // The oldest pack waiting opens, with its own day's week.
    final packWeek = c.tradingPost?.nextPackWeek ?? c.tradingPost?.packWeek;
    TradingPostCards? opened;
    await runGameAction(context, () async => opened = await c.openCardPack());
    final cards = opened;
    if (!mounted || cards == null) return;
    if (cards.opened.isEmpty) return setState(() => _cards = cards);
    // They show here only once it's been ripped open, not as it fades in.
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (_, _, _) => PackRevealScreen(
          cards: cards.opened,
          newCards: cards.newlyOpened,
          weekOf: c.weekOf,
          week: packWeek == null ? null : c.weekOf(packWeek),
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
    if (mounted) setState(() => _cards = cards);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return SessionBuilder(
      listenable: c,
      builder: (context) {
        final cards = _cards;
        final text = Theme.of(context).textTheme;
        final packs = c.tradingPost?.packs ?? 0;
        final packReady = packs > 0;
        final medalPacks = c.tradingPost?.medalPacks ?? 0;
        final packWeek = c.tradingPost?.packWeek;
        return Scaffold(
          appBar: AppBar(title: const Text('Trading Post')),
          body: _loading && cards == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  children: [
                                    if (packReady)
                                      // The packs waiting, side by side.
                                      Wrap(
                                        spacing: 6,
                                        children: [
                                          for (var i = 0; i < packs; i++)
                                            Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                // Room for the badge over its corner.
                                                Padding(
                                                  padding: const EdgeInsets.only(
                                                    top: 10,
                                                    right: 10,
                                                  ),
                                                  child: BoosterPack(
                                                    width: 34,
                                                    // Each in its own day's rate-up week's colours.
                                                    week: switch (c.tradingPost?.packWeekAt(i)) {
                                                      final week? => c.weekOf(week),
                                                      null => null,
                                                    },
                                                  ),
                                                ),
                                                // A daily pack's time left; medal
                                                // packs, the last ones, wait on.
                                                if (i < packs - medalPacks)
                                                  Positioned(
                                                    top: 0,
                                                    right: 0,
                                                    child: _TimeLeftBadge(
                                                      left: TradingPostScreen.packTimeLeft(
                                                        index: i,
                                                        dailyPacks: packs - medalPacks,
                                                        now: DateTime.now(),
                                                        dayEndsAt: c.dayEndsAt,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                        ],
                                      )
                                    else
                                      const Icon(Icons.inventory_2_rounded, size: 48),
                                    const SizedBox(height: 8),
                                    Text(
                                      packReady || packWeek != null
                                          ? TradingPostScreen.packsTitle(
                                              packs,
                                              medalPacks: medalPacks,
                                            )
                                          : 'No packs yet',
                                      style: text.titleLarge,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      packReady
                                          ? TradingPostScreen.packsText(
                                              packs,
                                              medalPacks: medalPacks,
                                            )
                                          : TradingPostScreen.noPacksText(
                                              cardsCame: packWeek != null,
                                              firstCardsOn: switch (c.tradingPost?.nextCallsOn) {
                                                final day? => c.dayLabel(day),
                                                null => null,
                                              },
                                            ),
                                      textAlign: TextAlign.center,
                                    ),
                                    if (packWeek != null) ...[
                                      const SizedBox(height: 8),
                                      Chip(
                                        avatar: const Icon(Icons.date_range_rounded),
                                        label: Text(
                                          TradingPostScreen.packWeekText(c.weekOf(packWeek)),
                                        ),
                                      ),
                                    ],
                                    if (packReady) ...[
                                      const SizedBox(height: 12),
                                      BusyButton(
                                        onPressed: _openPack,
                                        icon: const Icon(Icons.card_giftcard_rounded),
                                        child: const Text('Open pack'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            if (cards != null && cards.opened.isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Text('In the pack', style: text.titleMedium),
                              const SizedBox(height: 8),
                              _Opened(cards: cards.opened, weekOf: c.weekOf),
                            ],
                            const SizedBox(height: 16),
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.style_rounded),
                                title: const Text('Your cards'),
                                subtitle: Text(switch (cards?.cards.length ?? 0) {
                                  0 => 'None yet',
                                  1 => '1 card',
                                  final n => '$n cards',
                                }),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CardsScreen(controller: c),
                                  ),
                                ),
                              ),
                            ),
                            ...[
                              const SizedBox(height: 8),
                              Card(
                                child: ListTile(
                                  leading: Badge(
                                    isLabelVisible: (c.tradingPost?.tradeOffers ?? 0) > 0,
                                    label: Text('${c.tradingPost?.tradeOffers ?? 0}'),
                                    child: const Icon(Icons.swap_horiz_rounded),
                                  ),
                                  title: const Text('Trades'),
                                  subtitle: Text(
                                    TradingPostScreen.tradesText(c.tradingPost?.tradeOffers ?? 0),
                                  ),
                                  trailing: const Icon(Icons.chevron_right_rounded),
                                  onTap: _trades,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Text('Calls to arms', style: text.titleMedium),
                            Text(
                              "A week's heroes raise an army of cards, and join whoever assembles it.",
                              style: text.bodySmall,
                            ),
                            const SizedBox(height: 8),
                            if (c.tradingPost case TradingPostStatus(
                              nextCallsWeek: final week?,
                              nextCallsOn: final day?,
                            ))
                              Card(
                                child: ListTile(
                                  leading: const Icon(Icons.schedule_rounded),
                                  title: Text(
                                    TradingPostScreen.nextCallsText(
                                      c.weekOf(week),
                                      c.dayLabel(day),
                                    ),
                                  ),
                                ),
                              ),
                            if (cards == null || cards.calls.isEmpty)
                              const Card(
                                child: ListTile(
                                  leading: Icon(Icons.flag_outlined),
                                  title: Text('No calls to answer'),
                                  subtitle: Text(
                                    "They come with the heroes of the weeks that reach the Trading Post, "
                                    "from the heroes you don't have yet.",
                                  ),
                                ),
                              )
                            else
                              for (final call in cards.calls)
                                Card(
                                  // A hero you have: greyed out, still there to look at.
                                  color: call.owned
                                      ? Theme.of(context).colorScheme.surfaceContainerLow
                                      : null,
                                  child: ListTile(
                                    textColor: call.owned ? Theme.of(context).disabledColor : null,
                                    leading: Opacity(
                                      opacity: call.owned ? 0.4 : 1,
                                      child: SizedBox(
                                        width: 48,
                                        height: 56,
                                        child: FittedBox(
                                          child: Standee(card: call.hero, width: 96),
                                        ),
                                      ),
                                    ),
                                    title: Text("${call.hero.subject}'s ${call.hero.title}"),
                                    subtitle: Text(
                                      call.owned
                                          ? '${'★' * call.heroStars} · Week ${c.weekOf(call.week)} · '
                                                '${TradingPostScreen.ownedText}'
                                          : '${'★' * call.heroStars} · Week ${c.weekOf(call.week)} · '
                                                '${call.size} cards, ${call.target} ★',
                                    ),
                                    trailing: Icon(
                                      call.owned
                                          ? Icons.lock_outline_rounded
                                          : Icons.chevron_right_rounded,
                                    ),
                                    onTap: () => _answer(call, cards.cards),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

/// The cards of the pack just opened, once it's been ripped open.
class _Opened extends StatelessWidget {
  const _Opened({required this.cards, required this.weekOf});

  final List<TradingCard> cards;
  final int Function(int day) weekOf;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final card in cards)
          SizedBox(
            key: ValueKey(card.id),
            width: 150,
            child: TradingCardTile(card: card, week: weekOf(card.week)),
          ),
      ],
    );
  }
}

/// A waiting daily pack's time left, in a bubble on its top right like a
/// resting character's days: a clock and "4d", or "7h" in its last day.
class _TimeLeftBadge extends StatelessWidget {
  const _TimeLeftBadge({required this.left});

  final Duration left;

  @override
  Widget build(BuildContext context) => CornerBadge(
    icon: Icons.schedule_rounded,
    text: TradingPostScreen.packTimeLeftText(left),
    tooltip: TradingPostScreen.packTimeLeftTooltip(left),
  );
}
