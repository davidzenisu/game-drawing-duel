import 'daily_loop.dart';
import 'models.dart';

/// A finished season's recap: your own season, told like a "wrapped", and
/// every player's season totals. It opens on the first day of the next
/// season, for good; speed mode has none. Nothing to play and nothing to win.
class SeasonRecap {
  const SeasonRecap({
    required this.season,
    required this.players,
    required this.you,
    this.others = const [],
  });

  final int season;

  /// Every player's season, in roster order.
  final List<RecapPlayer> players;

  /// Your own season.
  final RecapYou you;

  /// The drawings of the challengers the other players drew that were fought
  /// in the season's weeks, by day: hundreds, so they load in the background,
  /// each null if it couldn't be loaded.
  final List<Future<Sketch?>> others;

  /// How many challengers the entire server drew, yours included.
  int get serverDrawings => you.drawings.length + others.length;

  /// The players who share the first place of [stat], none if nobody scored.
  List<Player> championsOf(PlayerStatKind stat) => [
    for (final p in players)
      if (p.statOf(stat)?.champion ?? false) p.player,
  ];
}

/// Your own season: the pages of your story.
class RecapYou {
  const RecapYou({
    required this.drawings,
    required this.boostStars,
    required this.top,
    this.boostsGiven = 0,
    this.fan,
    this.favourite,
    this.bestWin,
    this.nemesis,
    this.hurrier,
  });

  /// The challengers you drew that were fought in the season's weeks, by day.
  final List<CharacterCard> drawings;

  /// The boost stars they got, from everyone (chance's too).
  final int boostStars;

  /// The player who gave them the most boost stars.
  final RecapPlayerTotal? fan;

  /// The boost stars you gave the challengers fought in the season (chance's
  /// too), and the player whose challengers got the most of them.
  final int boostsGiven;
  final RecapPlayerTotal? favourite;

  /// Your three most boosted challengers, the most boosted first.
  final List<RecapBoosted> top;

  /// The strongest challenger you defeated, and the strongest that defeated
  /// you in a fight you sent fighters to.
  final RecapFight? bestWin;
  final RecapFight? nemesis;

  /// The player whose hurries hit you most, with a few of their messages.
  final RecapPlayerTotal? hurrier;
}

/// One of your most boosted challengers: its boost stars, and the most it
/// could have got (every player who could boost it giving it all of their
/// stars of the day).
class RecapBoosted {
  const RecapBoosted({required this.card, required this.stars, required this.possible});

  final CharacterCard card;
  final int stars;
  final int possible;

  /// Its share of the most it could have got, from 0 to 1.
  double get share => possible == 0 ? 0 : (stars / possible).clamp(0, 1);
}

/// A fight of yours: the challenger, its stars in the fight and your
/// fighters' as the fight counted them, with their win rate extra stars
/// ([extraStars], [yourExtraStars]), its day, and whether you gave it up
/// ([surrendered]: no fighters, 0 stars).
class RecapFight {
  const RecapFight({
    required this.card,
    required this.stars,
    required this.yourStars,
    required this.day,
    this.extraStars = 0,
    this.yourExtraStars = 0,
    this.surrendered = false,
  });

  final CharacterCard card;
  final int stars;
  final int yourStars;
  final int day;
  final int extraStars;
  final int yourExtraStars;
  final bool surrendered;
}

/// A player and how much: your biggest fan's boost stars, the ones you gave
/// your favourite, or your hurrier's hurries and their [messages], newest
/// first.
class RecapPlayerTotal {
  const RecapPlayerTotal({required this.player, required this.value, this.messages = const []});

  final Player player;
  final int value;
  final List<String> messages;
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
}
