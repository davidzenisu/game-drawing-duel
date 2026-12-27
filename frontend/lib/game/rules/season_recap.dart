import 'daily_loop.dart';
import 'models.dart';

/// A finished season's recap: what it crowned, its worlds' bosses, how every
/// player did and its highlights. It opens on the first day of the next
/// season, for good; speed mode has none. Nothing to play and nothing to win.
class SeasonRecap {
  const SeasonRecap({
    required this.season,
    required this.weeks,
    required this.players,
    this.mostBoosted,
    this.mostWins,
  });

  final int season;

  /// Its weeks, oldest first.
  final List<RecapWeek> weeks;

  /// Every player's season, in roster order.
  final List<RecapPlayer> players;

  /// The challenger fought in the season with the most boost stars, and its
  /// stars.
  final RecapHighlight? mostBoosted;

  /// The hero that won the most fights in the season, and how many.
  final RecapHighlight? mostWins;

  /// The players who share the first place of [stat], none if nobody scored.
  List<Player> championsOf(PlayerStatKind stat) => [
    for (final p in players)
      if (p.statOf(stat)?.champion ?? false) p.player,
  ];
}

/// A drawing of the recap, with what got it there.
class RecapCard {
  const RecapCard({required this.card, this.place, this.stars, this.stage});

  final CharacterCard card;

  /// A crowned hero's place: in its week's ranking or its Arena.
  final int? place;

  /// A weekly hero's own and boost stars, or a boss's stars in its world.
  final int? stars;

  /// A boss: the name of the stage it's the boss of.
  final String? stage;
}

/// A week of a season: its weekly heroes and Arena winners, and its world's
/// bosses. A week's Arena is decided the week after and its world opens the
/// week after that, so the last weeks fill in after the season is over.
class RecapWeek {
  const RecapWeek({
    required this.week,
    required this.day,
    required this.heroes,
    required this.arena,
    required this.bosses,
    this.world,
  });

  /// Its number, week 0 the launch week, and its last day.
  final int week;
  final int day;
  final List<RecapCard> heroes;
  final List<RecapCard> arena;

  /// Its world's name, once it's generated, and its bosses, stage by stage.
  final String? world;
  final List<RecapCard> bosses;
}

/// A player's season total of a stat ([PlayerStatKind.busyStreak]: their
/// longest streak in the season), the trophies of it they won in the
/// season's weeks, and whether they're one of its season champions.
class RecapStat {
  const RecapStat({
    required this.stat,
    required this.value,
    required this.trophies,
    required this.champion,
  });

  final PlayerStatKind stat;
  final int value;
  final int trophies;
  final bool champion;
}

class RecapPlayer {
  const RecapPlayer({required this.player, required this.stats});

  final Player player;
  final List<RecapStat> stats;

  RecapStat? statOf(PlayerStatKind stat) => stats.where((s) => s.stat == stat).firstOrNull;

  int get trophies => stats.fold(0, (sum, s) => sum + s.trophies);
}

/// A highlight of the season: its card, and the boost stars it got or the
/// fights it won.
class RecapHighlight {
  const RecapHighlight({required this.card, required this.value});

  final RecapCard card;
  final int value;
}
