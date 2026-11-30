import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/sketch_canvas.dart';

/// This week's win rates, from last week's Arena votes: every player as a
/// card, each opening the pairs of players that give extra stars to them or
/// against them.
class WinRatesScreen extends StatefulWidget {
  const WinRatesScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<WinRatesScreen> createState() => _WinRatesScreenState();
}

class _WinRatesScreenState extends State<WinRatesScreen> {
  WeekWinRates? _rates;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// The win rates kept on the device, or asked again with [refresh].
  Future<void> _load({bool refresh = false}) async {
    setState(() => _loading = true);
    final rates = await runGameQuery(context, () => widget.controller.winRates(refresh: refresh));
    if (!mounted) return;
    setState(() {
      _rates = rates ?? (refresh ? _rates : null);
      _loading = false;
    });
  }

  void _open(Player player) {
    final rates = _rates;
    if (rates == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerWinRatesScreen(controller: widget.controller, player: player, rates: rates),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rates = _rates;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Win rates'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : () => _load(refresh: true),
          ),
        ],
      ),
      body: _loading && _rates == null
          ? const Center(child: CircularProgressIndicator())
          : rates == null
          ? const Center(
              child: Padding(padding: EdgeInsets.all(24), child: Text('Speed mode has no win rates.')),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      // The first Arena is voted on in the second week.
                      '${widget.controller.weekOf(widget.controller.day) < 3 ? 'No win rates yet: they start once the first Arena is over, in week 3.' : 'From the Arena votes of days ${rates.fromDay} to ${rates.toDay}, on the challengers of days ${(rates.fromDay - 7).clamp(1, rates.toDay)} to ${rates.toDay - 7}.'} '
                      "Clearly win the Arena matchups against a player's portraits for +${WinRates.stars} ★ against "
                      'them the week after.',
                      style: textTheme.bodyMedium,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: _HowItWorks()),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 170,
                      mainAxisExtent: 250,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                    ),
                    itemCount: widget.controller.server.players.length,
                    itemBuilder: (context, i) {
                      final player = widget.controller.server.players[i];
                      return _PlayerCard(
                        player: player,
                        drawing: basicDrawingOf(widget.controller, player),
                        onShow: () => _open(player),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

/// [player]'s basic (1 star) drawing, their preview wherever they're
/// picked, if it's known: the one from the initial setup first.
CharacterCard? basicDrawingOf(GameSession controller, Player player) {
  final basics = [
    ...controller.pool,
    ...controller.collection.map((o) => o.card),
  ].where((c) => c.rarity == Rarity.basic && c.subject == player.name);
  return basics.where((c) => c.day == 0).firstOrNull ?? basics.firstOrNull;
}

String _name(Player player) => player.isYou ? '${player.name} (you)' : player.name;

/// A player's basic drawing, or a blank card while there's none.
class _Preview extends StatelessWidget {
  const _Preview({required this.drawing, required this.width});

  final CharacterCard? drawing;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: CardboardCard(
      child: switch (drawing) {
        final card? => SketchView(card.sketch),
        null => const Center(child: Icon(Icons.person_rounded, color: Colors.black26)),
      },
    ),
  );
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({required this.player, required this.drawing, required this.onShow});

  final Player player;
  final CharacterCard? drawing;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onShow,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              Expanded(
                child: Center(child: _Preview(drawing: drawing, width: 110)),
              ),
              const SizedBox(height: 6),
              Text(
                _name(player),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonal(
                  onPressed: onShow,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Win rates', maxLines: 1, softWrap: false, textAlign: TextAlign.center),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// [player]'s pairs of players this week that change stars on either side:
/// theirs against each other player, side by side; then, folded, the ones
/// that came close.
class PlayerWinRatesScreen extends StatelessWidget {
  const PlayerWinRatesScreen({super.key, required this.controller, required this.player, required this.rates});

  final GameSession controller;
  final Player player;
  final WeekWinRates rates;

  WinRate? _rate(Player of, Player against) =>
      rates.rates.where((r) => r.player.name == of.name && r.against.name == against.name).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final pairs = [
      for (final other in controller.server.players)
        if (other.name != player.name) (other: other, theirs: _rate(player, other), others: _rate(other, player)),
    ];
    bool stars(WinRate? r) => (r?.extraStars ?? 0) > 0;
    final changing = [
      for (final m in pairs)
        if (stars(m.theirs) || stars(m.others)) m,
    ];
    final close = [
      for (final m in pairs)
        if (!stars(m.theirs) && !stars(m.others) && ((m.theirs?.close ?? false) || (m.others?.close ?? false))) m,
    ];
    Widget pair(({Player other, WinRate? theirs, WinRate? others}) m) => _PairCard(
      player: player,
      drawing: basicDrawingOf(controller, player),
      rate: m.theirs,
      other: m.other,
      otherDrawing: basicDrawingOf(controller, m.other),
      otherRate: m.others,
    );
    return Scaffold(
      appBar: AppBar(title: Text(_name(player))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (changing.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('No extra stars for or against ${player.name} this week.', textAlign: TextAlign.center),
            ),
          for (final m in changing) pair(m),
          if (close.isNotEmpty)
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Card(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ExpansionTile(
                    title: Text('Close (${close.length})'),
                    subtitle: const Text('Just missed the extra star'),
                    childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    children: [for (final m in close) pair(m)],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A pair of players side by side, with how many matchups counted and how
/// many voters they came from.
class _PairCard extends StatelessWidget {
  const _PairCard({
    required this.player,
    required this.drawing,
    required this.rate,
    required this.other,
    required this.otherDrawing,
    required this.otherRate,
  });

  final Player player;
  final CharacterCard? drawing;
  final WinRate? rate;
  final Player other;
  final CharacterCard? otherDrawing;
  final WinRate? otherRate;

  @override
  Widget build(BuildContext context) {
    final counted = rate ?? otherRate;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Card(
          margin: const EdgeInsets.only(top: 12),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _MatchupSide(player: player, drawing: drawing, rate: rate),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text('vs', style: Theme.of(context).textTheme.titleMedium),
                    ),
                    Expanded(
                      child: _MatchupSide(player: other, drawing: otherDrawing, rate: otherRate),
                    ),
                  ],
                ),
                if (counted != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${_count(counted.matchups, 'matchup')} from ${_count(counted.voters, 'voter')}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One side of a matchup: the player, their extra stars, their record and
/// the wins it takes.
class _MatchupSide extends StatelessWidget {
  const _MatchupSide({required this.player, required this.drawing, required this.rate});

  final Player player;
  final CharacterCard? drawing;
  final WinRate? rate;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final rate = this.rate;
    final stars = rate?.extraStars ?? 0;
    // Only the side that got the extra stars, or came close, shows what it
    // takes.
    final needed = rate?.winsNeeded;
    final shown = rate != null && needed != null && (stars > 0 || rate.close);
    return Card(
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            _Preview(drawing: drawing, width: 80),
            const SizedBox(height: 6),
            Text(_name(player), maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.titleSmall),
            // Every line keeps its room on both sides, so the two cards are
            // the same size and line up whichever side has the extra stars.
            _Line(
              visible: stars > 0,
              child: Text(
                '+$stars ★',
                style: textTheme.titleMedium?.copyWith(color: AppPalette.rarityLegend, fontWeight: FontWeight.w900),
              ),
            ),
            _Line(
              visible: rate != null && rate.wins > 0,
              child: Text('won ${rate?.wins ?? 0} of ${rate?.matchups ?? 0}', style: textTheme.bodySmall),
            ),
            _Line(
              visible: shown,
              child: Text(shown ? _needed(rate, needed) : '', textAlign: TextAlign.center, style: textTheme.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}

/// What [rate] needed for its extra stars, e.g. "11 needed", "10 needed ·
/// 1 short" or "6 needed · 3 voters needed".
String _needed(WinRate rate, int needed) {
  if (rate.extraStars > 0) return '$needed needed';
  if (rate.wins < needed) return '$needed needed · ${needed - rate.wins} short';
  return '$needed needed · ${WinRates.minVoters} voters needed';
}

/// A line that keeps its room when hidden.
class _Line extends StatelessWidget {
  const _Line({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Visibility(visible: visible, maintainSize: true, maintainAnimation: true, maintainState: true, child: child);
}

/// How the win rates work, folded.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: ExpansionTile(
      title: const Text('How it works'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 8),
      childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      children: [Text(howWinRatesWork(), style: Theme.of(context).textTheme.bodyMedium)],
    ),
  );
}

/// How the win rates work, e.g. "Challengers count for the player they
/// show. Each player's first 3 votes on a pair of players count, and it
/// takes votes from at least 3 players. The fewer matchups, the clearer the
/// win has to be: 4 of 4, 6 of 7, 8 of 10, 11 of 15, 14 of 20. Draws don't
/// count."
String howWinRatesWork() {
  final examples = [
    for (final n in const [4, 7, 10, 15, 20]) '${WinRates.winsNeeded(n)} of $n',
  ];
  return 'A vote for a challenger showing Sam over one showing Alex is a matchup Sam won against Alex: '
      'challengers count for the player they show. '
      "Each player's first ${WinRates.matchupsPerVoter} votes on a pair of players count, and it takes votes "
      'from at least ${WinRates.minVoters} players. The fewer matchups, the clearer the win has to be: '
      "${examples.join(', ')}. Draws don't count.";
}

/// [n] of [thing], e.g. "1 voter" or "14 matchups".
String _count(int n, String thing) => '$n $thing${n == 1 ? '' : 's'}';
