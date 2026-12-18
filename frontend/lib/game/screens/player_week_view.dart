import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import 'fight_history_screen.dart';
import 'fight_replay_screen.dart';
import 'ranking_screen.dart';

/// The categories whose counts [PlayerWeekView] shows the makings of.
const playerWeekKinds = {
  PlayerStatKind.mostWins,
  PlayerStatKind.mostBoosted,
  PlayerStatKind.mostHurried,
  PlayerStatKind.mostPrompted,
};

/// What [player]'s count of [stat] last week is made of, below its
/// leaderboard: a dropdown of every player, in the leaderboard's order,
/// picks whose. Giant Slayer shows every fight they had, by day, each
/// marked won (a green check) or lost (a red X), and by chance when chance
/// picked the fighters, how many it counted above them (a tap replays one); Grand Artist the
/// challengers they drew and Prompt Engineer the ones drawn from titles they wrote (a tap opens
/// its details), each on its card of last week's challengers ranking.
/// Hurry Crew shows who sent the hurries that hit them, by day, never their
/// messages.
class PlayerWeekView extends StatefulWidget {
  const PlayerWeekView({
    super.key,
    required this.controller,
    required this.stat,
    required this.player,
    required this.onPlayerChanged,
    this.refreshes = 0,
  });

  final GameSession controller;

  /// Last week's ranking of one of [playerWeekKinds].
  final PlayerStat stat;
  final Player player;
  final ValueChanged<Player> onPlayerChanged;

  /// How often the screen was refreshed: once it was, the answers are
  /// asked again rather than taken as kept on the device, and each new
  /// refresh asks them again.
  final int refreshes;

  @override
  State<PlayerWeekView> createState() => _PlayerWeekViewState();
}

class _PlayerWeekViewState extends State<PlayerWeekView> {
  /// Asked once each (until the next refresh), the answers kept on the
  /// device anyway.
  late Future<WeekRanking?> _ranking = widget.controller.weekRanking(refresh: _refreshed);
  final Map<String, Future<PlayerWeekDetails?>> _weeks = {};

  bool get _refreshed => widget.refreshes > 0;

  Future<PlayerWeekDetails?> _week(Player player) => _weeks.putIfAbsent(
    player.id,
    () => widget.controller.playerWeek(player, refresh: _refreshed),
  );

  @override
  void didUpdateWidget(PlayerWeekView old) {
    super.didUpdateWidget(old);
    if (widget.refreshes != old.refreshes) {
      _weeks.clear();
      _ranking = widget.controller.weekRanking(refresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final kind = widget.stat.kind;
    final players = [for (final placed in widget.stat.players) placed.player];
    final player = players.firstWhere((p) => p.id == widget.player.id, orElse: () => players.first);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Behind the ranking', style: text.titleMedium),
        Text(_intro(kind), style: text.bodySmall),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('player-week-${kind.key}'),
          initialValue: player.id,
          decoration: const InputDecoration(labelText: 'Player', border: OutlineInputBorder()),
          items: [
            for (final p in players)
              DropdownMenuItem(value: p.id, child: Text(p.isYou ? '${p.name} (you)' : p.name)),
          ],
          onChanged: (id) {
            if (id != null) widget.onPlayerChanged(players.firstWhere((p) => p.id == id));
          },
        ),
        const SizedBox(height: 12),
        _breakdown(context, kind, player),
      ],
    );
  }

  static String _intro(PlayerStatKind kind) => switch (kind) {
    PlayerStatKind.mostWins =>
      'Every fight a player had, by day: the ones they won with fighters they picked count, and the ones they gave '
          'up against an unwinnable challenger (${Stars.unwinnable} ★ or more). Tap one to replay it.',
    PlayerStatKind.mostBoosted => 'The challengers a player drew. Tap one for its details.',
    PlayerStatKind.mostHurried => 'Who hurried a player, by the day it hit.',
    PlayerStatKind.mostPrompted =>
      'The challengers drawn from titles a player wrote. Tap one for its details.',
    PlayerStatKind.busyStreak => '',
  };

  Widget _breakdown(BuildContext context, PlayerStatKind kind, Player player) => switch (kind) {
    PlayerStatKind.mostWins => _load(Future.wait([_week(player), _ranking]), (answers) {
      final week = answers[0] as PlayerWeekDetails?;
      final ranking = answers[1] as WeekRanking?;
      final fights = week?.fights ?? const <FightSetup>[];
      final cards = _cards(context, 'No fights.', [
        for (final fight in fights)
          rankedChallengerCard(
            _entryOf(fight, ranking),
            mark: FightResultMark(fight: fight),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => FightReplayScreen(fight: fight))),
          ),
      ]);
      if (week == null || fights.isEmpty) return cards;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${week.countedFights.length} counted of ${fights.length}',
            key: const ValueKey('player-week-counted'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          cards,
        ],
      );
    }),
    PlayerStatKind.mostBoosted => _load(
      _ranking,
      (ranking) => _cards(context, 'No challengers drawn by them were fought.', [
        for (final entry in ranking?.challengers ?? const <RankedChallenger>[])
          if (entry.card.artist == player.name) rankedChallengerCard(entry),
      ]),
    ),
    PlayerStatKind.mostPrompted => _load(
      _ranking,
      (ranking) => _cards(context, 'No challengers drawn from their titles were fought.', [
        for (final entry in ranking?.challengers ?? const <RankedChallenger>[])
          if (!entry.defaultPrompt && entry.promptAuthor?.id == player.id)
            rankedChallengerCard(entry),
      ]),
    ),
    PlayerStatKind.mostHurried => _load(
      _week(player),
      (week) => _hurries(context, week?.hurries ?? const []),
    ),
    PlayerStatKind.busyStreak => const SizedBox.shrink(),
  };

  /// The ranking's entry of [fight]'s challenger: all of last week's fights
  /// are against its challengers. One it doesn't have shows without a
  /// place.
  static RankedChallenger _entryOf(FightSetup fight, WeekRanking? ranking) =>
      ranking?.challengers.where((c) => c.card.id == fight.challenger.id).firstOrNull ??
      RankedChallenger(
        card: fight.challenger,
        stars: fight.challengerStars,
        fights: 0,
        wins: 0,
        place: null,
      );

  static Widget _load<T>(Future<T> future, Widget Function(T answer) builder) => FutureBuilder<T>(
    future: future,
    builder: (context, snapshot) {
      if (snapshot.hasError) return const Text("Couldn't load it. Try the refresh button.");
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(
          child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator()),
        );
      }
      return builder(snapshot.data as T);
    },
  );

  static Widget _cards(BuildContext context, String none, List<Widget> cards) => cards.isEmpty
      ? Text(none, style: Theme.of(context).textTheme.bodyMedium)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final card in cards)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: card),
          ],
        );

  /// The hurries by the day they hit, newest last, each with who sent it.
  static Widget _hurries(BuildContext context, List<ReceivedHurry> hurries) {
    final text = Theme.of(context).textTheme;
    if (hurries.isEmpty) return Text('Nobody hurried them.', style: text.bodyMedium);
    final byDay = <int, List<ReceivedHurry>>{};
    for (final hurry in hurries) {
      byDay.putIfAbsent(hurry.day, () => []).add(hurry);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, day) in byDay.values.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              Text(fightDate(day.first.date), style: text.titleSmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hurry in day)
                    Chip(
                      avatar: const Icon(Icons.timer_outlined, size: 18),
                      label: Text(
                        hurry.sender.isYou ? '${hurry.sender.name} (you)' : hurry.sender.name,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// How [fight] went for its owner: a green check and "Won", or a red X and
/// "Lost", the words in the usual text colour; and "By chance" when chance
/// picked the fighters, which Giant Slayer doesn't count. A fight given up
/// is "Lost · Gave up", or, against an unwinnable challenger, which Giant
/// Slayer counts, "Won · Unwinnable".
class FightResultMark extends StatelessWidget {
  const FightResultMark({super.key, required this.fight});

  final FightSetup fight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final won = fight.fightersWin || fight.unwinnable;
    final note = fight.byChance
        ? 'By chance'
        : fight.unwinnable
        ? 'Unwinnable'
        : fight.surrendered
        ? 'Gave up'
        : fight.forfeited
        ? 'Lost on One more'
        : fight.oneMore > 0
        ? 'One more'
        : null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          won ? Icons.check_rounded : Icons.close_rounded,
          size: 18,
          color: won ? Colors.green.shade700 : Colors.red.shade700,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: won ? 'Won' : 'Lost'),
                if (note != null)
                  TextSpan(
                    text: ' · $note',
                    style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
            style: theme.textTheme.labelLarge,
          ),
        ),
      ],
    );
  }
}
