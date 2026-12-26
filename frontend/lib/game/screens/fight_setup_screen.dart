import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/upgrades.dart';
import '../widgets/card_art.dart';
import '../widgets/fight_stage.dart';
import '../widgets/game_action.dart';
import '../widgets/hold_still.dart';
import '../widgets/rest_badge.dart';
import 'fight_replay_screen.dart';

/// Step 4: pick up to four fighters against a challenger the others boosted
/// yesterday. Its boosts stay secret until you lock in, then the stars
/// decide and the fight plays out. After a fight, a character rests a few
/// days, by its rarity. Or give up instead: against an unwinnable
/// challenger ([Stars.isUnwinnable]), that still earns the win's pull.
///
/// With [oneMore], the same against the challenger One more offers.
class FightSetupScreen extends StatefulWidget {
  const FightSetupScreen({super.key, required this.controller, this.oneMore = false});

  final GameSession controller;
  final bool oneMore;

  @override
  State<FightSetupScreen> createState() => _FightSetupScreenState();
}

class _FightSetupScreenState extends State<FightSetupScreen> {
  final List<OwnedCard> _picked = [];

  /// While the roster is open over the stage, the stage holds still (see
  /// [HoldStill]), so only the roster takes frames.
  bool _rosterOpen = false;

  /// This week's win rates, once loaded: the star changes your fighters
  /// bring against the challenger's player.
  WeekWinRates? _rates;

  late final bool _christmas = widget.controller.isChristmasChallenger(_challenger);
  late final CharacterCard _challenger = widget.oneMore
      ? widget.controller.oneMoreChallenger!
      : widget.controller.fightChallenger!;

  bool _fought = false;

  Future<void> _leaveOneMore() async {
    final controller = widget.controller;
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave without fighting?'),
        content: const Text(
          "You accepted One more, so it has to be fought. If you leave, today's rewards are lost: your wins stay wins, "
          'but they earn nothing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep picking'),
          ),
          FilledButton(
            key: const ValueKey('confirm-leave-one-more'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    final done = await runGameAction(context, controller.abandonOneMore);
    if (!done || !mounted) return;
    _fought = true;
    Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    _loadRates();
  }

  Future<void> _loadRates() async {
    try {
      final rates = await widget.controller.winRates();
      if (mounted) setState(() => _rates = rates);
    } on Object {
      // Without them, the picker just shows no star changes.
    }
  }

  /// The win rate star change [card] brings against today's challenger:
  /// its extra stars, minus the challenger's against it.
  int _starChange(CharacterCard card) {
    final rates = _rates;
    if (rates == null) return 0;
    final against = _challenger.subject;
    return rates.extraStars(card.subject, against) - rates.extraStars(against, card.subject);
  }

  /// The extra stars [fighters] and the challenger get from the win rates.
  (int yours, int challenger) _extraStarsOf(List<FighterEntry> fighters) {
    final rates = _rates;
    if (rates == null) return (0, 0);
    final against = _challenger.subject;
    return (
      fighters.fold(0, (sum, f) => sum + rates.extraStars(f.card.subject, against)),
      fighters.fold(0, (sum, f) => sum + rates.extraStars(against, f.card.subject)),
    );
  }

  int _yourExtraStars(List<FighterEntry> fighters) => _extraStarsOf(fighters).$1;

  /// What the picked fighters' win rates change, if anything.
  String? _winRateSummary(List<FighterEntry> fighters) {
    final (yours, theirs) = _extraStarsOf(fighters);
    if (yours == 0 && theirs == 0) return null;
    return 'Win rates: ${[if (yours > 0) 'your fighters +$yours ★', if (theirs > 0) 'the challenger +$theirs ★'].join(' · ')}';
  }

  /// Why [owned] can't be picked right now, or null: a short label for its
  /// card, below the player it portrays, and the reason, shown when it's
  /// tapped, like the campaign's.
  ({String label, String reason})? _blocked(OwnedCard owned) {
    if (_picked.contains(owned)) return null;
    final controller = widget.controller;
    final subject = owned.card.subject;
    final restDays = controller.restDaysLeft(owned);
    if (restDays > 0) {
      return (
        label: 'Resting, ${backIn(restDays)}',
        reason:
            '${owned.card.title} rests after its last fight: it is ${controller.backOn(restDays)}.',
      );
    }
    if (controller.portraysChallenger(owned, _challenger)) {
      return (
        label: 'Challenger',
        reason:
            "${widget.oneMore ? 'The' : "Today's"} challenger portrays $subject: your fighters can't portray the "
            "challenger's player.",
      );
    }
    if (_picked.any((o) => o.card.subject == subject)) {
      return (
        label: 'In your team',
        reason:
            'Your team already has a fighter portraying $subject: pick fighters of different players.',
      );
    }
    if (_picked.length >= FightSetup.maxFighters) {
      return (
        label: 'Team full',
        reason: 'Your team has ${FightSetup.maxFighters} fighters already: take one out first.',
      );
    }
    return null;
  }

  /// Says why [owned] can't be picked in a message that goes away by
  /// itself, or with the next tap anywhere.
  void _explain(BuildContext context, String reason) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(reason),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _openRoster() async {
    setState(() => _rosterOpen = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          void toggle(OwnedCard owned) {
            setState(() => _picked.contains(owned) ? _picked.remove(owned) : _picked.add(owned));
            setSheetState(() {});
          }

          // The ones that can't fight today come last: the challenger's
          // player's first, then the resting ones, back soonest first.
          final controller = widget.controller;
          final available = controller.fightersAgainst(_challenger);
          final roster = [
            ...available,
            ...controller.collection.where((o) => !available.contains(o)).toList()
              ..sort((a, b) => controller.restDaysLeft(a).compareTo(controller.restDaysLeft(b))),
          ];
          // Its own messenger, so the messages show above the sheet; any tap
          // dismisses the one showing.
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: ScaffoldMessenger(
              child: Builder(
                builder: (context) => Listener(
                  onPointerDown: (_) => ScaffoldMessenger.of(context).hideCurrentSnackBar(),
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: Column(
                      children: [
                        Text(
                          'Your roster · ${_picked.length}/${FightSetup.maxFighters} picked',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Expanded(
                          child: GridView.builder(
                            padding: const EdgeInsets.all(16),
                            // Every hero built at once, so their pictures are made right away
                            // rather than while scrolling to them.
                            scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
                            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                              maxCrossAxisExtent: 130,
                              // Room for a label over three lines, at larger font sizes too.
                              mainAxisExtent: 176 + MediaQuery.textScalerOf(context).scale(72),
                              crossAxisSpacing: 8,
                              mainAxisSpacing: 8,
                            ),
                            itemCount: roster.length,
                            itemBuilder: (context, index) {
                              final owned = roster[index];
                              final selected = _picked.contains(owned);
                              final blocked = _blocked(owned);
                              final restDays = controller.restDaysLeft(owned);
                              return InkWell(
                                // No ripple: it repaints the whole sheet for every frame it spreads; the
                                // border shows the pick.
                                splashFactory: NoSplash.splashFactory,
                                borderRadius: BorderRadius.circular(12),
                                onTap: blocked == null
                                    ? () => toggle(owned)
                                    : () => _explain(context, blocked.reason),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: selected
                                          ? Theme.of(context).colorScheme.primary
                                          : Colors.transparent,
                                      width: 3,
                                    ),
                                  ),
                                  child: Opacity(
                                    opacity: blocked == null ? 1 : 0.4,
                                    child: Column(
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Standee(
                                              card: owned.card,
                                              width: 90,
                                              effects: owned.shown,
                                              element: owned.element,
                                              still: true,
                                            ),
                                            if (restDays > 0)
                                              Positioned(
                                                top: 0,
                                                right: 0,
                                                child: RestBadge(days: restDays),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        // Many stars and a badge shrink to fit the tile.
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              StarRow(rarity: owned.card.rarity, size: 12),
                                              if (_starChange(owned.card) case final change
                                                  when change != 0) ...[
                                                const SizedBox(width: 4),
                                                StarChangeBadge(change: change),
                                              ],
                                            ],
                                          ),
                                        ),
                                        // The player it portrays, in full: a long name shrinks.
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(owned.card.subject, maxLines: 1),
                                        ),
                                        // Why it can't be picked, in short; tapping it says more.
                                        Text(
                                          blocked?.label ?? owned.card.title,
                                          maxLines: 3,
                                          textAlign: TextAlign.center,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context).textTheme.labelSmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Done'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() => _rosterOpen = false);
  }

  /// Gives up today's fight once confirmed, then shows how it ended. The
  /// challenger's stars stay secret until then.
  Future<void> _surrender() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Give up this fight?'),
        content: Text(
          "Think today's challenger can't be beaten? Give up instead of picking fighters: it counts as a loss, and "
          "the challenger's artist gets its stars (up to ${Stars.victoryMax}). If it has ${Stars.unwinnable} ★ or more, more than any team can "
          'beat, you still get the pull a win earns, without the stars; otherwise you get nothing. Its stars stay '
          'secret until you give up.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep fighting'),
          ),
          FilledButton(
            key: const ValueKey('confirm-surrender'),
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Give up'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final controller = widget.controller;
    final done = await runGameAction(context, controller.surrender);
    final fight = controller.yourFight;
    if (!done || fight == null || !mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<bool>(
        builder: (_) => FightReplayScreen(
          fight: fight,
          christmas: _christmas,
          rewardPulls: controller.pullsForWin(fight),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final challenger = _challenger;
    final locked = widget.oneMore ? null : controller.yourFight;
    final List<FighterEntry> fighters =
        locked?.fighters ?? [for (final o in _picked) FighterEntry.fromOwned(o)];
    return PopScope(
      // An accepted One more must be fought: leaving asks first.
      canPop: !widget.oneMore || _fought,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.oneMore && !_fought) _leaveOneMore();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.oneMore
                ? 'One more: double or nothing'
                : locked == null
                ? 'Pick your fighters'
                : locked.surrendered
                ? 'Fight given up'
                : 'Fighters locked in',
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: HoldStill(
                still: _rosterOpen,
                child: FightStage(
                  theme: challenger.scenery,
                  christmas: _christmas,
                  challenger: challenger,
                  fighters: fighters,
                  showEmptySlots: locked == null,
                  onSlotTap: locked == null ? (_) => _openRoster() : null,
                  starChanges: [for (final f in fighters) _starChange(f.card)],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: locked != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            locked.surrendered
                                ? 'You gave up against ${locked.challengerTotal} ★: '
                                      '${locked.unwinnable ? 'unwinnable, so you got the pull, without the stars' : 'a loss'}.'
                                : '${locked.wonOnStars ? 'You won' : 'You lost'}: ${locked.fighterTotal} ★ against '
                                      '${locked.challengerTotal} ★'
                                      '${_extraStars(locked)}'
                                      '${locked.forfeited ? ', then lost it on One more' : ''}.',
                            textAlign: TextAlign.center,
                          ),
                          for (final more in controller.oneMoreFights)
                            Text(
                              'One more against ${more.challenger.subject}: '
                              '${more.wonOnStars ? 'won' : 'lost'}, ${more.fighterTotal} ★ against ${more.challengerTotal} ★'
                              '${more.forfeited ? ', then lost on One more' : ''}.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    FightReplayScreen(fight: locked, christmas: _christmas),
                              ),
                            ),
                            icon: const Icon(Icons.play_circle_fill_rounded),
                            label: Text(locked.surrendered ? 'See the result' : 'Watch the fight'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'The challenger has ${Stars.challengerBase} ★ plus the boosts it got yesterday, secret '
                            'until you lock in. Bring more: ties go to the challenger.',
                            textAlign: TextAlign.center,
                          ),
                          if (widget.oneMore) ...[
                            const SizedBox(height: 4),
                            Text(
                              'At stake: +${controller.heldPulls} pull${controller.heldPulls == 1 ? '' : 's'} · '
                              '+${controller.heldStars} ★ from today\'s wins. Lose and they\'re all lost.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ],
                          if (_winRateSummary(fighters) case final summary?) ...[
                            const SizedBox(height: 4),
                            Text(
                              summary,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _openRoster,
                                  icon: const Icon(Icons.groups_rounded),
                                  label: const Text('Roster'),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: BusyButton(
                                  onPressed: _picked.isEmpty
                                      ? null
                                      : () async {
                                          final locked = await runGameAction(
                                            context,
                                            () => widget.oneMore
                                                ? controller.fightOneMore(_picked)
                                                : controller.submitFighters(_picked),
                                          );
                                          final fight = widget.oneMore
                                              ? controller.oneMoreFights.lastOrNull
                                              : controller.yourFight;
                                          if (!locked || fight == null || !context.mounted) return;
                                          _fought = true;
                                          // The stars decide right away: watch the fight.
                                          await Navigator.of(context).pushReplacement(
                                            MaterialPageRoute<bool>(
                                              builder: (_) => FightReplayScreen(
                                                fight: fight,
                                                christmas: _christmas,
                                                rewardPulls: controller.pullsForWin(fight),
                                                controller: controller,
                                              ),
                                            ),
                                          );
                                        },
                                  icon: const Icon(Icons.lock_rounded),
                                  child: Text(
                                    'Lock in ${_picked.length}/${FightSetup.maxFighters} · '
                                    '${Stars.ofTeam(_picked.map((o) => o.card.rarity)) + _yourExtraStars(fighters)} ★',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (controller.canSurrender && !widget.oneMore) ...[
                            const SizedBox(height: 4),
                            TextButton.icon(
                              key: const ValueKey('surrender'),
                              onPressed: _surrender,
                              icon: const Icon(Icons.flag_rounded),
                              label: const Text("Give up: can't be won"),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The win rate extra stars in [fight]'s stars, if any.
String _extraStars(FightSetup fight) {
  final parts = [
    if (fight.fighterExtraStars > 0) 'yours +${fight.fighterExtraStars}',
    if (fight.challengerExtraStars > 0) "the challenger's +${fight.challengerExtraStars}",
  ];
  return parts.isEmpty ? '' : ' (win rate extra stars: ${parts.join(', ')})';
}
