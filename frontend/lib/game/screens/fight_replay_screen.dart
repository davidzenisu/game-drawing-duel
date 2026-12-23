import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../sound.dart';
import '../widgets/animated_fight.dart';
import '../widgets/fight_stage.dart';
import '../widgets/game_action.dart';
import 'fight_setup_screen.dart';

/// Stops today's One more chain: the held rewards are paid (by the day's
/// end anyway, if this fails).
void declineOneMoreQuietly(GameSession controller) {
  if (!controller.rewardsHeld) return;
  unawaited(controller.declineOneMore().catchError((Object _) {}));
}

/// Plays out a fight that ends with the outcome the stars decided. A fight
/// given up has nothing to play out: the challenger stands alone and the
/// outcome shows right away.
///
/// With [controller], right after a win, it offers One more.
class FightReplayScreen extends StatefulWidget {
  const FightReplayScreen({
    super.key,
    required this.fight,
    this.christmas = false,
    this.rewardPulls,
    this.controller,
  });

  final FightSetup fight;

  /// Decorates the scenery on the day of a Christmas challenger's fight;
  /// later replays are plain.
  final bool christmas;

  /// The pulls a win earned you, shown right after you locked in your
  /// fighters; null for replays.
  final int? rewardPulls;

  /// The session right after you fought; null for replays.
  final GameSession? controller;

  @override
  State<FightReplayScreen> createState() => _FightReplayScreenState();
}

class _FightReplayScreenState extends State<FightReplayScreen> {
  late final List<FightBeat> _beats = FightScript.build(
    fighterCount: widget.fight.fighters.length,
    fightersWin: widget.fight.wonOnStars,
    random: Random(widget.fight.id.hashCode),
  );
  bool _skip = false;
  late bool _finished = widget.fight.surrendered;

  /// Whether you left for One more.
  bool _oneMore = false;

  Future<void> _fightOneMore() async {
    final controller = widget.controller;
    if (controller == null) return;
    final left = FightSetup.maxOneMore - controller.oneMoreFights.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Fight One more?'),
        content: Text(
          "Double or nothing: fight another of today's challengers. Win and keep it all, lose and today's wins "
          'are lost too, with their rewards (+${controller.heldPulls} pull${controller.heldPulls == 1 ? '' : 's'} · '
          '+${controller.heldStars} ★).\n\n'
          "Once you go, you have to fight: leave without fighting and you lose today's rewards. "
          '${left == 1 ? 'This is your last One more today.' : 'Up to $left more today.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep my rewards'),
          ),
          FilledButton(
            key: const ValueKey('confirm-one-more'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Fight One more'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final accepted = await runGameAction(context, controller.acceptOneMore);
    if (!accepted || !mounted) return;
    _oneMore = true;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<bool>(
        builder: (_) => FightSetupScreen(controller: controller, oneMore: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_oneMore && widget.controller != null) {
          declineOneMoreQuietly(widget.controller!);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('The fight'),
          actions: [
            if (!_finished)
              TextButton(onPressed: () => setState(() => _skip = true), child: const Text('Skip')),
          ],
        ),
        body: Stack(
          children: [
            Positioned.fill(
              child: widget.fight.surrendered
                  ? FightStage(
                      theme: widget.fight.challenger.scenery,
                      christmas: widget.christmas,
                      challenger: widget.fight.challenger,
                      fighters: const [],
                    )
                  : AnimatedFight(
                      fight: widget.fight,
                      christmas: widget.christmas,
                      beats: _beats,
                      skip: _skip,
                      onFinished: () => setState(() => _finished = true),
                    ),
            ),
            if (_finished)
              Positioned.fill(
                child: FightOutcome(
                  fight: widget.fight,
                  rewardPulls: widget.rewardPulls,
                  controller: widget.controller,
                  onOneMore: _fightOneMore,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Reveals how a fight ended: each side's stars count up, the side with
/// more stands out and the winner drops in. Tap to see it all at once. A
/// fight given up shows "Gave up" on the fighters' side.
class FightOutcome extends StatefulWidget {
  const FightOutcome({
    super.key,
    required this.fight,
    this.rewardPulls,
    this.controller,
    this.onOneMore,
  });

  final FightSetup fight;

  /// The pulls a win earned you, shown with its victory stars; null
  /// shows no reward.
  final int? rewardPulls;

  /// The session right after you fought; null for replays.
  final GameSession? controller;

  final VoidCallback? onOneMore;

  @override
  State<FightOutcome> createState() => _FightOutcomeState();
}

class _FightOutcomeState extends State<FightOutcome> with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  bool _verdictHeard = false;

  @override
  void initState() {
    super.initState();
    // The verdict's jingle plays as the winner drops in (or at once when tapped).
    _reveal
      ..addListener(() {
        if (_verdictHeard || _reveal.value < 0.74) return;
        _verdictHeard = true;
        sound.fightResult(won: widget.fight.fightersWin);
      })
      ..forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) _reveal.value = 1;
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fight = widget.fight;
    final fightersWin = fight.wonOnStars;
    final text = Theme.of(context).textTheme;
    final controller = widget.controller;
    final offer = controller?.oneMoreChallenger != null && fight.held && widget.onOneMore != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _reveal.value = 1,
      child: AnimatedBuilder(
        animation: _reveal,
        builder: (context, _) {
          final t = _reveal.value;
          final appear = const Interval(0, 0.12, curve: Curves.easeOut).transform(t);
          // The fighters' stars count up, then the challenger's, then the
          // side with more stands out and the winner drops in.
          final fighterCount = const Interval(0.1, 0.38, curve: Curves.easeOut).transform(t);
          final challengerCount = const Interval(0.4, 0.68, curve: Curves.easeOut).transform(t);
          final standOut = const Interval(0.7, 0.82, curve: Curves.easeOutBack).transform(t);
          final verdict = const Interval(0.74, 1, curve: Curves.elasticOut).transform(t);
          return ColoredBox(
            color: Colors.black.withValues(alpha: 0.5 * appear),
            child: Center(
              child: Opacity(
                opacity: appear,
                child: Transform.scale(
                  scale: 0.85 + 0.15 * appear,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Card(
                      margin: const EdgeInsets.all(16),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: _StarTally(
                                    label: fight.surrendered
                                        ? (fight.owner.isYou
                                              ? 'You gave up'
                                              : '${fight.owner.name} gave up')
                                        : 'Fighters',
                                    stars: (fight.fighterTotal * fighterCount).round(),
                                    detail: fight.surrendered
                                        ? 'No fighters'
                                        : [
                                            '${fight.fighters.length} fighter${fight.fighters.length == 1 ? '' : 's'}',
                                            if (fight.fighterExtraStars > 0)
                                              '+${fight.fighterExtraStars} from win rates',
                                            if (fight.fighterAbilityStars != 0)
                                              '−${fight.fighterAbilityStars.abs()} ignored by the boss',
                                          ].join(' · '),
                                    wins: fightersWin,
                                    standOut: standOut,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 28),
                                  child: Text('vs', style: text.titleMedium),
                                ),
                                Expanded(
                                  child: _StarTally(
                                    label: [
                                      fight.challenger,
                                      ...fight.companions,
                                    ].map((c) => c.subject).join(' & '),
                                    stars: (fight.challengerTotal * challengerCount).round(),
                                    detail: [
                                      fight.boostStars == 0
                                          ? 'No boosts'
                                          : '${Stars.challengerBase} + ${fight.boostStars} from boosts',
                                      if (fight.arenaStars > 0)
                                        '+${fight.arenaStars} from the Arena',
                                      if (fight.companions.isNotEmpty)
                                        '+${fight.companionStars} from ${fight.companions.map((c) => c.subject).join(' & ')}',
                                      if (fight.challengerExtraStars > 0)
                                        '+${fight.challengerExtraStars} from win rates',
                                      if (fight.bossAbilityStars > 0)
                                        '+${fight.bossAbilityStars} from its ability',
                                    ].join(' · '),
                                    wins: !fightersWin,
                                    standOut: standOut,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Opacity(
                              opacity: const Interval(0.74, 0.8).transform(t),
                              child: Transform.translate(
                                offset: Offset(0, (1 - verdict) * -24),
                                child: Column(
                                  children: [
                                    const Icon(
                                      Icons.emoji_events_rounded,
                                      size: 56,
                                      color: AppPalette.rarityLegend,
                                    ),
                                    Text(
                                      fightersWin
                                          ? 'The fighters win!'
                                          : fight.companions.isEmpty
                                          ? '${fight.challenger.subject} wins!'
                                          : 'The challengers win!',
                                      textAlign: TextAlign.center,
                                      style: text.headlineSmall?.copyWith(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    if (fight.unwinnable)
                                      Text(
                                        'Unwinnable: ${Stars.unwinnable} ★ or more, more than any team can beat.',
                                        textAlign: TextAlign.center,
                                      )
                                    else if (fight.surrendered)
                                      Text(
                                        'Giving up only earns a pull against ${Stars.unwinnable} ★ or more.',
                                        textAlign: TextAlign.center,
                                      )
                                    else if (fight.fighterTotal == fight.challengerTotal)
                                      const Text('Ties go to the challenger.'),
                                    if (fight.forfeited)
                                      const Text(
                                        'Lost on One more, like all its wins.',
                                        textAlign: TextAlign.center,
                                      )
                                    else if (controller != null &&
                                        fight.oneMore > 0 &&
                                        !fightersWin)
                                      Text(
                                        'Lost on One more: today\'s ${fight.oneMore == 1 ? 'win is' : '${fight.oneMore} wins are'} '
                                        'lost too, with ${fight.oneMore == 1 ? 'its' : 'their'} rewards.',
                                        textAlign: TextAlign.center,
                                      ),
                                    if (widget.rewardPulls case final pulls?
                                        when fight.unwinnable) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        '+$pulls pull${pulls == 1 ? '' : 's'} · no victory ★',
                                        style: text.titleMedium?.copyWith(color: AppPalette.ticket),
                                      ),
                                    ],
                                    if (widget.rewardPulls case final pulls?
                                        when fight.fightersWin) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        _rewards(pulls, fight, controller),
                                        textAlign: TextAlign.center,
                                        style: text.titleMedium?.copyWith(color: AppPalette.ticket),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (offer) ...[
                              Text(
                                'One more: fight another of today\'s challengers. Win and keep it all, lose and '
                                'lose today\'s wins too.',
                                textAlign: TextAlign.center,
                                style: text.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () => Navigator.of(context).pop(),
                                      child: const Text('Keep them'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: FilledButton.icon(
                                      key: const ValueKey('one-more'),
                                      onPressed: widget.onOneMore,
                                      icon: const Icon(Icons.casino_rounded),
                                      label: const Text('One more'),
                                    ),
                                  ),
                                ],
                              ),
                            ] else
                              FilledButton(
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('Back'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// What a win earned, or with One more, all of today's wins.
String _rewards(int pulls, FightSetup fight, GameSession? controller) {
  String earned(int pulls, int stars) => '+$pulls pull${pulls == 1 ? '' : 's'} · +$stars victory ★';
  if (controller == null || fight.oneMore == 0 && !fight.held) {
    return earned(pulls, fight.victoryStars);
  }
  final wins = [
    ?controller.yourFight,
    ...controller.oneMoreFights,
  ].where((f) => f.fightersWin).toList();
  final total = earned(
    wins.fold(0, (sum, f) => sum + controller.pullsForWin(f)),
    wins.fold(0, (sum, f) => sum + f.victoryStars),
  );
  final count = wins.length == 1 ? "today's win" : "today's ${wins.length} wins";
  return fight.held ? '$total held for $count' : '$total for $count';
}

/// One side's stars, counting up; the winning side grows and turns green
/// once [standOut] runs, the other fades.
class _StarTally extends StatelessWidget {
  const _StarTally({
    required this.label,
    required this.stars,
    required this.detail,
    required this.wins,
    required this.standOut,
  });

  final String label;
  final int stars;
  final String detail;
  final bool wins;
  final double standOut;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Opacity(
      opacity: wins ? 1 : 1 - 0.45 * standOut.clamp(0.0, 1.0),
      child: Transform.scale(
        scale: wins ? 1 + 0.15 * standOut : 1,
        child: Column(
          children: [
            Text(label, style: text.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              '$stars ★',
              style: text.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
                color: wins
                    ? Color.lerp(
                        text.headlineMedium?.color,
                        AppPalette.victory,
                        standOut.clamp(0.0, 1.0),
                      )
                    : null,
              ),
            ),
            Text(detail, style: text.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
