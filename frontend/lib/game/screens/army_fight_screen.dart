import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import '../widgets/animated_fight.dart';
import '../widgets/army_stage.dart';
import 'pull_reveal_screen.dart';

/// A call to arms answered: the [army] fights the [call]'s hero and always
/// beats it, on the boss's scenery, the army in three rows (the boss, the
/// wanted cards, the others), only their life shown. Then the hero comes
/// out of a CALL TO ARMS box like a pull ([PullRevealScreen]). It's only
/// the animation of sending the army: nothing is kept of the fight.
class ArmyFightScreen extends StatefulWidget {
  const ArmyFightScreen({
    super.key,
    required this.call,
    required this.army,
    required this.hero,
    this.onRevealed,
  });

  final CallToArms call;
  final List<TradingCard> army;

  /// The hero who joins you.
  final CharacterCard hero;

  /// Called once the hero's box, which takes the fight's place, is closed.
  final VoidCallback? onRevealed;

  /// The army's rows, top to bottom: the boss, then the wanted cards, then
  /// the others, each in the army's order; empty rows left out.
  static List<List<TradingCard>> rows(CallToArms call, List<TradingCard> army) {
    final wanted = {for (final w in call.wanted) w.card.id};
    final boss = army.where((c) => c.role == CardRole.boss).take(1).toList();
    final rest = army.where((c) => !boss.contains(c));
    return [
      boss,
      [
        for (final c in rest)
          if (wanted.contains(c.card.id)) c,
      ],
      [
        for (final c in rest)
          if (!wanted.contains(c.card.id)) c,
      ],
    ].where((row) => row.isNotEmpty).toList();
  }

  /// Shows the army's fight, then the hero's box, done once both are
  /// gone, whichever way they're left.
  static Future<void> show(
    BuildContext context, {
    required CallToArms call,
    required List<TradingCard> army,
    required CharacterCard hero,
  }) async {
    final revealed = Completer<void>();
    void done() {
      if (!revealed.isCompleted) revealed.complete();
    }

    final fight = Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ArmyFightScreen(call: call, army: army, hero: hero, onRevealed: done),
      ),
    );
    // The fight's route ends when the box replaces it (true), or when
    // it's left before (null): only then is there no box to wait for.
    if (await fight != true) done();
    return revealed.future;
  }

  @override
  State<ArmyFightScreen> createState() => _ArmyFightScreenState();
}

class _ArmyFightScreenState extends State<ArmyFightScreen> {
  late final _rows = ArmyFightScreen.rows(widget.call, widget.army);
  late final _beats = FightScript.build(
    fighterCount: widget.army.length,
    fightersWin: true,
    random: Random(widget.call.id.hashCode),
  );
  bool _skip = false;
  Timer? _timer;

  /// A moment for the K.O. to sink in, then the hero's box: straight
  /// away when skipped, or with animations off.
  void _finished() {
    final now = _skip || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    _timer = Timer(now ? Duration.zero : const Duration(milliseconds: 1200), _reveal);
  }

  void _reveal() {
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement<void, bool>(
          PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 400),
            pageBuilder: (_, _, _) => PullRevealScreen(
              outcomes: [PullOutcome(card: widget.hero, isNew: true, copies: 1)],
              box: PullBox.callToArms,
            ),
            transitionsBuilder: (_, animation, _, child) =>
                FadeTransition(opacity: animation, child: child),
          ),
          result: true,
        )
        .whenComplete(() => widget.onRevealed?.call());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final boss = _rows.first.first;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Call to arms'),
        actions: [
          if (!_skip)
            TextButton(onPressed: () => setState(() => _skip = true), child: const Text('Skip')),
        ],
      ),
      body: AnimatedFight.staged(
        fighterCount: widget.army.length,
        beats: _beats,
        skip: _skip,
        onFinished: _finished,
        stage: (context, wrap) => ArmyStage(
          theme: boss.theme,
          hero: widget.hero,
          rows: [
            for (final row in _rows) [for (final c in row) c.card],
          ],
          wrap: wrap,
        ),
      ),
    );
  }
}
