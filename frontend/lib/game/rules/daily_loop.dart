import 'dart:math';

import 'models.dart';
import 'themes.dart';
import 'upgrades.dart';

/// Every challenger goes through a 4 day loop, and every day each player
/// works on a different stage of it:
///   1. choose a player for a description and write their challenger title,
///   2. draw a challenger from a prompt someone wrote the day before,
///   3. spread boost stars across a few of the challengers drawn the day
///      before,
///   4. pick up to four fighters against a challenger drawn two days
///      before; the stars decide right away.
/// Once a week, the [Finale] ranks the week's challengers.
abstract final class LoopStep {
  static const prompt = 1;
  static const draw = 2;
  static const boost = 3;
  static const fight = 4;
}

/// Speed mode: a one-off session of about 20 minutes. Its setup and days
/// run on timers, back to back; a day ends early once everyone is done.
/// Challenger prompts are written on the first days only, so the last days
/// finish the loop; after the last day the session is over.
abstract final class SpeedMode {
  static const setup = Duration(seconds: 300);
  static const days = [
    Duration(seconds: 60),
    Duration(seconds: 120),
    Duration(seconds: 180),
    Duration(seconds: 180),
    Duration(seconds: 120),
    Duration(seconds: 60),
  ];
  static const lastPromptDay = 3;

  /// The whole session, if no day ends early.
  static Duration get total => days.fold(setup, (a, b) => a + b);
}

/// Step 3: every day, you spread the week's boost stars across up to
/// [challengers] of the challengers drawn the day before, all of them on one
/// at most. Once the day is over, chance spreads the ones you left.
abstract final class Boost {
  static const challengers = 3;

  /// The stars to give a day in the first week and in speed mode; after
  /// that, [WeeklyBoost] balances them.
  static const stars = 3;
}

/// Each week starts from the week before's boost stars and changes them by
/// the heroes' share of the week before's decided fights from Monday to
/// Saturday, once there were at least [minFights]: winning at least a share
/// of [more] gives that many more stars (the most of every share reached),
/// less than a share of [fewer] that many fewer (the most of every share
/// undercut). Never fewer than [minStars] or more than [maxStars]. A week's
/// stars are the ones its challengers are boosted with: boosted the day
/// before they're fought, from the Sunday before to its Saturday. Speed mode
/// sessions have no weeks, so they keep [Boost.stars]. A week once set keeps
/// its stars on the server, even if these bands change.
abstract final class WeeklyBoost {
  static const minFights = 6;
  static const more = [(0.7, 1), (0.9, 2)];
  static const fewer = [(0.5, 1), (0.3, 2)];
  static const minStars = 3;
  static const maxStars = 6;

  /// How many boost stars more (or fewer) a week gives after the heroes won
  /// [heroWins] of the week before's [fights]. Shares compare in whole
  /// percents, so an edge like 70% of 10 is exact.
  static int step(int heroWins, int fights) {
    if (fights < minFights) return 0;
    final won = 100 * heroWins;
    int edge(double share) => (share * 100).round() * fights;
    final up = more.fold(0, (most, tier) => won >= edge(tier.$1) ? max(most, tier.$2) : most);
    final down = fewer.fold(0, (most, tier) => won < edge(tier.$1) ? max(most, tier.$2) : most);
    return up - down;
  }

  /// A week's boost stars: the week before's changed by [step], within
  /// [minStars] and [maxStars].
  static int stars(int previous, int step) => (previous + step).clamp(minStars, maxStars);
}

/// A week's boost stars a day, the ones its challengers are boosted with,
/// and why: the week before's ([previousStars]) changed by [step], the
/// heroes having won [heroWins] of its decided [fights], from [fromDay] to
/// [toDay] (Monday to Saturday).
class BoostBalance {
  const BoostBalance({
    required this.fromDay,
    required this.toDay,
    required this.fights,
    required this.heroWins,
    required this.previousStars,
    required this.step,
    required this.stars,
    this.minFights = WeeklyBoost.minFights,
  });

  final int fromDay;
  final int toDay;
  final int fights;
  final int heroWins;
  final int previousStars;
  final int step;
  final int stars;

  /// The fights it takes to change the stars.
  final int minFights;

  int get challengerWins => fights - heroWins;

  /// The heroes' share of the fights, in percent, rounded.
  int get heroPercent => fights == 0 ? 0 : (100 * heroWins / fights).round();

  /// Whether there were enough fights to count.
  bool get counted => fights >= minFights;

  /// How the stars changed from the week before's, within the limits.
  int get change => stars - previousStars;
}

/// Stars decide the fights: the fighters' rarities against the challenger's
/// stars and its boost stars.
abstract final class Stars {
  /// A challenger's stars before boosts.
  static const challengerBase = 3;

  /// A challenger's stars with [boostStars].
  static int ofChallenger(int boostStars) => challengerBase + boostStars;

  /// A challenger with this many stars (its own and boost stars) or more is
  /// unwinnable for a team on its own: four legends at most reach it, and
  /// ties go to the challenger. Giving up against one still earns the win's
  /// pull, without its stars.
  static const unwinnable = 16;

  /// Whether a challenger with [boostStars] is [unwinnable].
  static bool isUnwinnable(int boostStars) => ofChallenger(boostStars) >= unwinnable;

  /// The stars of a team: its rarities'. Upgrades don't count (yet).
  static int ofTeam(Iterable<Rarity> team) => team.fold(0, (sum, rarity) => sum + rarity.stars);

  /// The fighters win with more stars than the boosted challenger, each side
  /// with its [WinRates] extra stars; ties go to the challenger.
  static bool fightersWin(
    int fighterStars,
    int boostStars, {
    int fighterExtraStars = 0,
    int challengerExtraStars = 0,
  }) => fighterStars + fighterExtraStars > ofChallenger(boostStars) + challengerExtraStars;

  /// The most victory stars a fight pays.
  static const victoryMax = 5;

  /// The stars a fight pays its winner, its owner or the challenger's
  /// artist: the difference between both sides' stars as they decided the
  /// fight, extra stars included, at most [victoryMax]. A tie, which the
  /// challenger wins, pays none; a fight given up pays the challenger's stars
  /// (the fighters have none).
  static int victory(int fighterTotal, int challengerTotal) =>
      min(victoryMax, (fighterTotal - challengerTotal).abs());
}

/// After each week, a player's characters get extra stars this week against
/// the players whose portraits theirs clearly beat in last week's Arena. A
/// vote for a challenger portraying one player over one portraying another
/// is a matchup the first player won; draws and matchups of two portraits of
/// the same player don't count, and each voter's first [matchupsPerVoter]
/// votes on a pair of players count. It takes matchups from at least
/// [minVoters] voters, and [winsNeeded] wins. The server counts them. Speed
/// mode sessions have none.
abstract final class WinRates {
  /// How many of each voter's votes on a pair of players count.
  static const matchupsPerVoter = 3;

  /// The voters a win rate takes.
  static const minVoters = 3;

  /// How sure, in percent, the wins must make it that a player's portraits
  /// are picked more often than not.
  static const confidence = 95;

  /// The extra stars a win rate gives.
  static const stars = 1;

  /// The fewest wins of [matchups] that make it at least [confidence]
  /// percent sure a player's portraits are picked more often than not, from
  /// a uniform prior on their share: P(Bin(matchups + 1, 1/2) <= wins). Null
  /// if even all of them don't.
  static int? winsNeeded(int matchups) {
    final total = BigInt.two.pow(matchups + 1);
    var below = BigInt.zero;
    var ways = BigInt.one; // (matchups + 1) choose wins.
    for (var wins = 0; wins <= matchups; wins++) {
      if (wins > 0) ways = ways * BigInt.from(matchups + 2 - wins) ~/ BigInt.from(wins);
      below += ways;
      if (below * BigInt.from(100) >= BigInt.from(confidence) * total) return wins;
    }
    return null;
  }

  /// The extra stars for winning [wins] of [matchups] last week, from
  /// [voters] different voters.
  static int extraStars(int wins, int matchups, int voters) {
    final needed = winsNeeded(matchups);
    return voters >= minVoters && needed != null && wins >= needed ? stars : 0;
  }
}

/// The time limit for drawing a challenger.
const challengerDrawTime = Duration(seconds: 90);

/// Free daily hurries: what one takes away when it hits, and when the
/// hurries a player receives hit. Every one counts.
/// Stars, the currency players collect: writing a challenger title and
/// drawing a challenger earn these, and a fight its winner its victory stars
/// ([FightSetup.victoryStars]). Checked against `shared/rules.json`.
abstract final class StarRewards {
  static const prompt = 3;
  static const challenger = 3;

  /// Stars buy a pull for this many: a pull tops up the pulls you're short
  /// of with them.
  static const pullPrice = 10;

  /// Before sending today's challenger, you can throw the drawing away and
  /// draw the prompt again: the first, second and third retry of a day cost
  /// these stars, and there are no more that day. None in speed mode.
  static const challengerRetries = [1, 2, 3];

  /// Once a week is over, the first place of each player stat wins a
  /// trophy worth these stars, as a gift; tied first places each win one.
  static const weekStat = 3;

  /// The Addict streak ([PlayerStatKind.busyStreak]) starts over every this
  /// many weeks, counted from the launch week: weeks 0 to 3, 4 to 7…
  static const addictRoundWeeks = 4;

  /// Writing a title for one of the players picked least this week earns
  /// these stars more, see [leastPickedOf].
  static const leastPicked = 1;

  /// How many of the least-picked players at most earn [leastPicked].
  static const leastPickedMax = 3;

  /// The players (by index in [picks], each one's picks this week) that earn
  /// [leastPicked]: the fewest picked first, a whole tie at a time, as long
  /// as there are [leastPickedMax] of them at most. A tie that would make
  /// more gets none, nor anyone after it, so it can be fewer, or none.
  static List<int> leastPickedOf(List<int> picks) {
    final chosen = <int>[];
    for (final count in picks.toSet().toList()..sort()) {
      final tied = [
        for (final (i, c) in picks.indexed)
          if (c == count) i,
      ];
      if (chosen.length + tied.length > leastPickedMax) break;
      chosen.addAll(tied);
    }
    return chosen..sort();
  }
}

abstract final class Hurries {
  /// The drawing time a hurry takes away when it hits.
  static const cut = Duration(seconds: 5);

  /// Hurries hit with between these times left, spread out.
  static const firstLeft = Duration(seconds: 55);
  static const lastLeft = Duration(seconds: 15);

  /// The longest short message a hurry's sender can add.
  static const messageMaxLength = 60;

  /// Quick picks for the message, in the send dialog.
  static const quickMessages = ['No pressure 😇', 'You can do it 💪', 'Hurry crew 👩‍🚀'];

  /// The time left at which each of a day's hurries hits, in the order they
  /// were sent, from a random share in [0, 1) each (its jitter).
  ///
  /// They're spread evenly: the window's time not taken by the cuts of the
  /// hurries before is split into one stretch per hurry, and each hits
  /// somewhere in its own, so together they never run past [lastLeft].
  static List<Duration> hits(List<double> jitters) {
    final first = _seconds(firstLeft), last = _seconds(lastLeft), cut = _seconds(Hurries.cut);
    final n = jitters.length;
    final room = max(0.0, first - last - (n - 1) * cut);
    return [
      for (final (i, jitter) in jitters.indexed)
        _duration(first - i * cut - room / n * (i + jitter)),
    ];
  }

  static double _seconds(Duration d) => d.inMicroseconds / Duration.microsecondsPerSecond;

  static Duration _duration(double seconds) =>
      Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round());
}

/// Step 1 of the daily loop: a title prompt for a challenger, written for a
/// theme and a character. Another player draws it the next day.
class ChallengerPrompt {
  const ChallengerPrompt({
    required this.id,
    required this.author,
    required this.subject,
    required this.theme,
    required this.title,
    required this.day,
    this.hint,
    this.premade = false,
  });

  final String id;
  final Player author;
  final Player subject;
  final DailyTheme theme;
  final String title;
  final int day;

  /// The description [author] chose [subject] and wrote [title] for, e.g. "a
  /// sauna regular"; null for a premade title.
  final String? hint;

  /// The question [author] answered, e.g. "Who is a sauna regular?".
  String? get question => hint == null ? null : 'Who is $hint?';

  /// [author] wrote nothing that day, so a premade title stands in.
  final bool premade;

  /// You wrote no title that day, so you draw the premade one standing in
  /// for yours: only the titles players wrote go to someone else.
  bool get yourOwnPremade => premade && author.isYou;
}

/// A character sent into a fight, with the effects it had at that time.
class FighterEntry {
  const FighterEntry({
    required this.card,
    this.effects = const [],
    this.element,
    this.extraStars = 0,
    this.abilityStars = 0,
  });

  factory FighterEntry.fromOwned(OwnedCard owned, {int extraStars = 0, int abilityStars = 0}) =>
      FighterEntry(
        card: owned.card,
        effects: List.unmodifiable(owned.shown),
        element: owned.element,
        extraStars: extraStars,
        abilityStars: abilityStars,
      );

  final CharacterCard card;
  final List<UpgradeEffect> effects;
  final ElementKind? element;

  /// Its [WinRates] extra stars against the challenger's player.
  final int extraStars;

  /// The stars a campaign boss's ability takes from it (below 0); 0 in the
  /// daily fights.
  final int abilityStars;
}

/// Step 4 of the daily loop: up to four fighters against a challenger the
/// others boosted the day before. The stars decide right away.
class FightSetup {
  FightSetup({
    required this.id,
    required this.owner,
    required this.challenger,
    required this.fighters,
    required this.day,
    required this.boostStars,
    this.challengerExtraStars = 0,
    this.arenaStars = 0,
    this.companions = const [],
    this.companionStarList = const [],
    this.campaign = false,
    this.bossAbilityStars = 0,
    this.byChance = false,
    this.surrendered = false,
    this.oneMore = 0,
    this.held = false,
    this.forfeited = false,
    this.storedVictoryStars,
  }) : assert(
         surrendered ? fighters.isEmpty : fighters.isNotEmpty && fighters.length <= maxFighters,
       );

  static const maxFighters = 4;

  /// One more fights a day at most.
  static const maxOneMore = 2;

  /// Whether [cards] could fight in one team: each portrays a different
  /// player, the challenger's player included.
  static bool differentPlayers(Iterable<CharacterCard> cards) =>
      cards.map((c) => c.subject).toSet().length == cards.length;

  final String id;
  final Player owner;
  final CharacterCard challenger;
  final List<FighterEntry> fighters;

  /// The day the fighters were picked.
  final int day;

  /// Whether chance picked the fighters, as [owner] picked none: Giant
  /// Slayer ([PlayerStatKind.mostWins]) doesn't count it.
  final bool byChance;

  /// Whether [owner] gave up instead of picking fighters: there are none,
  /// and the challenger wins ([GameSession.surrender]).
  final bool surrendered;

  /// 0 for the day's own fight, n for the n-th One more.
  final int oneMore;

  /// A win whose rewards wait for its One more chain to end.
  final bool held;

  /// A win lost on a later One more: it counts as a loss.
  final bool forfeited;

  /// Whether it was given up against an unwinnable challenger
  /// ([Stars.isUnwinnable]): it still earned the win's pull, without the
  /// stars, and Giant Slayer counts it as a win.
  bool get unwinnable => surrendered && Stars.isUnwinnable(boostStars);

  /// Whether Giant Slayer ([PlayerStatKind.mostWins]) counts it: a win with
  /// fighters [owner] picked, or giving up against an unwinnable challenger.
  bool get countsForGiantSlayer => !byChance && (fightersWin || unwinnable);

  /// The boost stars the challenger got the day before.
  final int boostStars;

  /// The challenger's [WinRates] extra stars against the fighters' players.
  final int challengerExtraStars;

  /// The challenger's extra stars as an Arena favourite, in a campaign
  /// fight (`Campaign.arenaStars`); 0 in the daily fights.
  final int arenaStars;

  /// The challengers fighting beside [challenger] in a campaign fight, each
  /// on its own standee; none in the daily fights.
  final List<CharacterCard> companions;

  /// Each of the [companions]' stars (their own, boost and Arena stars),
  /// before win rates, in the same order.
  final List<ChallengerStars> companionStarList;

  /// The [companions]' stars, all together.
  int get companionStars => companionStarList.fold(0, (a, b) => a + b.total);

  /// Whether it's a campaign fight, where the challengers' stars are known:
  /// they show on their nameplates.
  final bool campaign;

  /// The stars a campaign boss's ability takes from the fighters (below 0),
  /// all together.
  int get fighterAbilityStars => fighters.fold(0, (sum, f) => sum + f.abilityStars);

  /// The stars a campaign boss's ability gives it; 0 in the daily fights.
  final int bossAbilityStars;

  /// Every challenger's stars before win rates, [challenger] first.
  List<ChallengerStars> get challengerStarList => [
    ChallengerStars(boost: boostStars, arena: arenaStars),
    ...companionStarList,
  ];

  /// The fighters' rarities' stars, without their extra stars.
  int get fighterStars => Stars.ofTeam(fighters.map((f) => f.card.rarity));

  /// The fighters' [WinRates] extra stars, all together.
  int get fighterExtraStars => fighters.fold(0, (sum, f) => sum + f.extraStars);

  /// The challenger's own and boost stars, without its extra stars.
  int get challengerStars => Stars.ofChallenger(boostStars);

  /// Both sides' stars in the fight, extra stars included.
  int get fighterTotal => fighterStars + fighterExtraStars + fighterAbilityStars;
  int get challengerTotal =>
      challengerStars + arenaStars + companionStars + challengerExtraStars + bossAbilityStars;

  /// The victory stars the API stored with the fight: the challenger's stars
  /// for fights decided before victory stars. Null works them out.
  final int? storedVictoryStars;

  /// The stars the fight pays its winner ([Stars.victory]): its owner after
  /// a win, the challenger's artist after a loss.
  int get victoryStars =>
      storedVictoryStars ?? Stars.victory(surrendered ? 0 : fighterTotal, challengerTotal);

  /// A copy with other [held] and [forfeited].
  FightSetup withChain({bool held = false, bool forfeited = false}) => FightSetup(
    id: id,
    owner: owner,
    challenger: challenger,
    fighters: fighters,
    day: day,
    boostStars: boostStars,
    challengerExtraStars: challengerExtraStars,
    arenaStars: arenaStars,
    companions: companions,
    companionStarList: companionStarList,
    campaign: campaign,
    bossAbilityStars: bossAbilityStars,
    byChance: byChance,
    surrendered: surrendered,
    oneMore: oneMore,
    held: held,
    forfeited: forfeited,
    storedVictoryStars: storedVictoryStars,
  );

  /// Ties go to the challenger, and so does a fight given up.
  bool get wonOnStars => !surrendered && fighterTotal > challengerTotal;

  bool get fightersWin => wonOnStars && !forfeited;
}

/// Step 3 of the daily loop: one of yesterday's challengers you may boost,
/// and the boost stars you gave it today.
class BoostTarget {
  const BoostTarget({required this.challenger, this.stars = 0});

  final CharacterCard challenger;
  final int stars;
}

/// A challenger you encountered (drew, fought against or boosted) and how
/// it fared in its fights of the days before. Challengers aren't part of the
/// gacha pool.
/// A past day with fights to replay.
class FightDay {
  const FightDay({required this.day, required this.date});

  final int day;

  /// The calendar day it was played on.
  final DateTime date;
}

class ChallengerRecord {
  const ChallengerRecord({
    required this.card,
    required this.fights,
    required this.wins,
    this.starsToCollect = 0,
    this.starsCollected = 0,
  });

  final CharacterCard card;

  /// Decided fights against it.
  final int fights;

  /// Decided fights it won.
  final int wins;

  /// For its artist: the victory stars of every decided fight it won,
  /// to collect ([GameSession.collectChallengerStars]), and the ones
  /// collected already.
  final int starsToCollect;
  final int starsCollected;

  /// The share of its decided fights it won, or null before any was decided.
  double? get winRate => fights == 0 ? null : wins / fights;
}

/// One hit of an animated fight.
class FightBeat {
  const FightBeat({
    required this.attacker,
    required this.target,
    required this.damage,
    required this.challengerHp,
    required this.fighterHp,
  });

  /// The challenger.
  static const challenger = -1;

  /// All standing fighters attacking together.
  static const team = -2;

  /// [challenger], [team] or the index of a fighter.
  final int attacker;

  /// [challenger] or the index of a fighter.
  final int target;
  final int damage;
  final int challengerHp;
  final List<int> fighterHp;
}

/// Builds short fight animations.
abstract final class FightScript {
  static const maxHp = 100;

  /// A fight that ends with the outcome the stars decided. The fighters
  /// attack together, the challenger strikes one of them back.
  static List<FightBeat> build({
    required int fighterCount,
    required bool fightersWin,
    Random? random,
  }) {
    final rng = random ?? Random();
    int roll(int min, int max) => min + rng.nextInt(max - min + 1);
    var challengerHp = maxHp;
    final fighterHp = List.filled(fighterCount, maxHp);
    final beats = <FightBeat>[];
    void add(int attacker, int target, int damage) => beats.add(
      FightBeat(
        attacker: attacker,
        target: target,
        damage: damage,
        challengerHp: challengerHp,
        fighterHp: List.unmodifiable(fighterHp),
      ),
    );

    while (true) {
      // The team strikes. Losing teams never land the final blow.
      var damage = fightersWin ? roll(30, 48) : roll(10, 22);
      if (!fightersWin) damage = min(damage, max(0, challengerHp - 10));
      damage = min(damage, challengerHp);
      challengerHp -= damage;
      add(FightBeat.team, FightBeat.challenger, damage);
      if (challengerHp == 0) break;

      // The challenger strikes back at one fighter.
      final alive = [
        for (var i = 0; i < fighterCount; i++)
          if (fighterHp[i] > 0) i,
      ];
      final target = alive[rng.nextInt(alive.length)];
      var hit = fightersWin ? roll(20, 45) : roll(70, 100);
      if (fightersWin && alive.length == 1) hit = min(hit, max(0, fighterHp[target] - 10));
      hit = min(hit, fighterHp[target]);
      fighterHp[target] -= hit;
      add(FightBeat.challenger, target, hit);
      if (fighterHp.every((hp) => hp == 0)) break;
    }
    return beats;
  }
}

/// Once a week, the finale: the week's challengers are ranked one place at
/// a time ([order]) by their boost stars, then whether their artist has no
/// drawing ranked above them yet, then the boost stars all of their
/// artist's challengers got that week, then their win rate, then the latest
/// day they were drawn. A challenger counts for the week of its fight, two days after
/// it was drawn (titled on Monday, it's fought on Thursday; titled on
/// Friday, it's fought on Monday and counts for the next week). Once the
/// week is over (Sunday, UTC), its top [maxHeroes] (its 1st place) are
/// crowned weekly heroes and join the gacha pool, with the [rarities] of
/// their places. Finales from before crowned their top 3, and keep them.
abstract final class Finale {
  /// Whether [date] (UTC) is the last day of its week, the finale's.
  static bool isFinaleDate(DateTime date) => date.weekday == DateTime.sunday;

  /// The rarities of the weekly heroes by place: the 1st place a hero.
  static const rarities = [Rarity.hero];
  static const maxHeroes = 1;

  /// The indexes of a week's challengers, each (artist, boost stars, its
  /// artist's boost stars, fights won, fights, day), best first, picked one
  /// place at a time: the most boost stars, then one whose artist has no
  /// drawing ranked above it yet, then the most boost stars of its artist,
  /// then the best win rate (none without fights), then the latest day, then
  /// the first in [entries].
  static List<int> order(List<(Object, int, int, int, int, int)> entries) {
    final ranked = <Object>{};
    // Negative when [a] ranks above [b] for the next place.
    int compare(int i, int j) {
      final a = entries[i], b = entries[j];
      if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
      final (aRanked, bRanked) = (ranked.contains(a.$1), ranked.contains(b.$1));
      if (aRanked != bRanked) return aRanked ? 1 : -1;
      if (a.$3 != b.$3) return b.$3.compareTo(a.$3);
      // The win rates, none without fights.
      final (aWins, aFights) = a.$5 == 0 ? (0, 1) : (a.$4, a.$5);
      final (bWins, bFights) = b.$5 == 0 ? (0, 1) : (b.$4, b.$5);
      if (aWins * bFights != bWins * aFights) return (bWins * aFights).compareTo(aWins * bFights);
      if (a.$6 != b.$6) return b.$6.compareTo(a.$6);
      return i.compareTo(j);
    }

    final left = [for (var i = 0; i < entries.length; i++) i];
    final order = <int>[];
    while (left.isNotEmpty) {
      final best = left.reduce((i, j) => compare(i, j) <= 0 ? i : j);
      left.remove(best);
      order.add(best);
      ranked.add(entries[best].$1);
    }
    return order;
  }
}

/// A hero of the latest [Finale], now in the gacha pool with the rarity it
/// was crowned with (its [card]'s).
class WeeklyHero {
  const WeeklyHero({required this.card, required this.day, required this.stars, this.place = 1});

  final CharacterCard card;

  /// The finale day it was crowned on: the last day of its week.
  final int day;

  /// Its own stars plus its boost stars.
  final int stars;

  /// Its place in the week's ranking: 1, or up to 3 for finales from before.
  final int place;
}

/// A challenger in a week's ranking.
/// A campaign challenger's stars before win rates, by where they come from:
/// the ones every challenger is drawn with ([Stars.challengerBase]), its
/// [boost] stars and its [arena] stars as a crowd favourite. Its nameplate
/// shows them in three colors.
class ChallengerStars {
  const ChallengerStars({required this.boost, this.arena = 0});

  int get own => Stars.challengerBase;
  final int boost;
  final int arena;

  int get total => own + boost + arena;

  @override
  bool operator ==(Object other) =>
      other is ChallengerStars && other.boost == boost && other.arena == arena;

  @override
  int get hashCode => Object.hash(boost, arena);

  @override
  String toString() => 'ChallengerStars($own + $boost + $arena)';
}

class RankedChallenger {
  const RankedChallenger({
    required this.card,
    required this.stars,
    required this.fights,
    required this.wins,
    this.place = 1,
    this.heroRarity,
    this.artistBoostStars = 0,
    this.promptAuthor,
    this.defaultPrompt = false,
    this.boosts = const [],
    this.foughtBy = const [],
  });

  final CharacterCard card;

  /// Its own stars plus its boost stars.
  final int stars;

  /// Its fights by the end of the week, and how many of them it won.
  final int fights;
  final int wins;

  /// Its place in the ranking ([Finale.order]); a weekly hero's is the
  /// one it was crowned with. None for a challenger the ranking doesn't
  /// have, shown on its own (a fight's against one outside it).
  final int? place;

  /// The boost stars all of its artist's challengers ranked that week got,
  /// its own included: the ranking's first tiebreak.
  final int artistBoostStars;

  /// The rarity it was crowned with as a weekly hero; null if it wasn't
  /// (always in speed mode).
  final Rarity? heroRarity;

  bool get isWeeklyHero => heroRarity != null;

  /// Its fights won out of its fights, in percent; null without any.
  int? get winPercent => fights == 0 ? null : (100 * wins / fights).round();

  /// What [Finale.order] ranks it by.
  (Object, int, int, int, int, int) get rankedBy =>
      (card.artist, boostStars, artistBoostStars, wins, fights, card.day);

  /// This one at [place], crowned with [heroRarity] if given, with
  /// [artistBoostStars] if given.
  RankedChallenger at(int place, {Rarity? heroRarity, int? artistBoostStars}) => RankedChallenger(
    card: card,
    stars: stars,
    fights: fights,
    wins: wins,
    place: place,
    heroRarity: heroRarity ?? this.heroRarity,
    artistBoostStars: artistBoostStars ?? this.artistBoostStars,
    promptAuthor: promptAuthor,
    defaultPrompt: defaultPrompt,
    boosts: boosts,
    foughtBy: foughtBy,
  );

  /// Who wrote its prompt: the player before its artist. [defaultPrompt]
  /// when they wrote none, so it was drawn from a premade title.
  final Player? promptAuthor;
  final bool defaultPrompt;

  /// Its boost stars, by player.
  final List<ChallengerBoost> boosts;

  /// Its fights by the end of the week.
  final List<ChallengerFight> foughtBy;

  int get boostStars => stars - Stars.challengerBase;
}

/// Boost stars a player gave a challenger: their own, or spread by chance
/// from the ones they didn't give ([byChance], shown as "default").
class ChallengerBoost {
  const ChallengerBoost({required this.booster, required this.stars, this.byChance = false});

  final Player booster;
  final int stars;
  final bool byChance;
}

/// A fight of a challenger: who picked fighters against it, and whether it
/// won.
class ChallengerFight {
  const ChallengerFight({required this.player, required this.challengerWon});

  final Player player;
  final bool challengerWon;
}

/// The latest finished week's challengers, most stars first; the first
/// joined the gacha pool as a hero.
class WeekRanking {
  const WeekRanking({required this.day, required this.challengers});

  /// The last day of the week.
  final int day;
  final List<RankedChallenger> challengers;

  /// Its weekly heroes, by place.
  List<RankedChallenger> get heroes => [
    for (final c in challengers)
      if (c.isWeeklyHero) c,
  ]..sort((a, b) => (a.place ?? 0).compareTo(b.place ?? 0));
}

/// The Arena: everyone votes on matchups of two of the week before's
/// challengers that its finale didn't crown, never their own drawings, and
/// once that week of votes is over its top [maxWinners] become Arena
/// winners, for the Arena banner, with the [rarities] of their places: 1st a
/// legend, 2nd a hero, 3rd an adventurer.
///
/// Week X's challengers are fought in week X; the Arena of week X opens once
/// its finale is decided (on Monday of week X+1) and is decided once week
/// X+1 is over, so the first one opens in a server's second week, and the
/// Arena banner in its third. The server rates and ranks the votes
/// (`backend/app/arena.py`); both sides check these numbers against
/// `shared/rules.json`.
abstract final class Arena {
  static const rarities = [Rarity.legend, Rarity.hero, Rarity.adventurer];
  static const maxWinners = 3;

  /// How many days an Arena is voted on, from Monday to Sunday.
  static const votingDays = 7;

  /// A matchup takes two challengers: a week that leaves fewer has no Arena.
  static const minChallengers = 2;

  /// A day's first matchups earn [packStars] stars once all are voted on;
  /// voting goes on after them, unrewarded, up to the day's cap ([cap]).
  static const pack = 10;
  static const packStars = 3;

  /// A challenger takes part in this many matchups at least to be ranked,
  /// and crowned; the others are left unranked. An Arena where none does
  /// crowns nobody.
  static const minMatchups = 5;

  /// How many matchups you can vote on today, with [pairsLeft] pairs you
  /// haven't voted on at the start of the day and [daysLeft] days of the
  /// Arena, today included: as many as you like, as long as a [pack]'s
  /// pairs stay for every day after today, so the daily stars never run out
  /// before the Arena ends; but always the pack while pairs are left.
  static int cap(int pairsLeft, int daysLeft) {
    if (pairsLeft <= 0 || daysLeft <= 0) return 0;
    final spare = pairsLeft - pack * (daysLeft - 1);
    return min(pairsLeft, max(pack, spare));
  }
}

/// The Arena open today, as you see it ([Arena]).
class ArenaStatus {
  const ArenaStatus({
    required this.week,
    required this.endsOn,
    required this.challengers,
    required this.votesToday,
    required this.cap,
    required this.pack,
    this.packStars = Arena.packStars,
    this.rewarded = false,
  });

  /// The last day of its challengers' week, and the last day to vote.
  final int week;
  final int endsOn;

  /// How many challengers it holds.
  final int challengers;

  /// Your votes today, and the most you can cast today.
  final int votesToday;
  final int cap;

  /// The votes today's [packStars] take: the pack, or the cap if lower.
  final int pack;
  final int packStars;

  /// Whether today's pack earned its stars already.
  final bool rewarded;

  /// The votes left until today's stars; 0 once they're earned.
  int get packLeft => rewarded ? 0 : max(0, pack - votesToday);

  /// Whether there's no matchup for you today: you voted on all of them on
  /// the days before, or they all have a drawing of yours.
  bool get nothingToVoteOn => cap == 0;

  /// Whether you can vote again today.
  bool get canVote => votesToday < cap;
}

/// Your Arena today: its status and the next matchup to vote on, null at
/// today's cap or without pairs left, and the one after it, to show below
/// it (null if the next is today's last vote).
class ArenaRound {
  const ArenaRound({required this.status, this.matchup, this.next});

  /// Null when no Arena is open (the first week, a week with too few
  /// challengers before it, speed mode).
  final ArenaStatus? status;
  final (CharacterCard, CharacterCard)? matchup;
  final (CharacterCard, CharacterCard)? next;
}

/// Whether [a] and [b] are the same pair of challengers, in either order.
bool samePair((CharacterCard, CharacterCard)? a, (CharacterCard, CharacterCard)? b) =>
    a != null && b != null && {a.$1.id, a.$2.id}.containsAll([b.$1.id, b.$2.id]);

/// A winner of the latest Arena, now in the gacha pool with the rarity it
/// was crowned with.
class ArenaWinner {
  const ArenaWinner({required this.card, required this.week, required this.place});

  final CharacterCard card;

  /// The last day of its challengers' week.
  final int week;

  /// Its place in the Arena, 1 to [Arena.maxWinners].
  final int place;
}

/// A challenger's standing in one ranking of an Arena: everyone's, from all
/// of its votes, or a player's own, from their votes alone.
class ArenaStanding {
  const ArenaStanding({
    required this.place,
    required this.score,
    required this.matchups,
    this.rating = 1,
    this.opponents,
    this.qualified = true,
  });

  /// Its place in that ranking.
  final int place;

  /// Its score in its matchups (a draw counts a half), and how many.
  final double score;
  final int matchups;

  /// Its strength from that ranking's votes.
  final double rating;

  /// [rating] as shown, what places follow: "3.27".
  String get ratingText => rating.toStringAsFixed(2);

  /// How often it would beat an average drawing (strength 1), from
  /// [rating]: the Bradley–Terry chance rating / (rating + 1), 0.766 for
  /// 3.27. It follows the rating, so places follow it too.
  double get beatsAverage => rating / (rating + 1);

  /// [beatsAverage] as shown, in percent with one decimal: "76.6%".
  String get beatsAverageText => '${(beatsAverage * 100).toStringAsFixed(1)}%';

  /// How strong the challengers it met were: their average win share (a
  /// draw counts a half), once per matchup; null without matchups.
  final double? opponents;

  /// [opponents] in whole percent: 58; null without matchups.
  int? get opponentsPercent => switch (opponents) {
    final share? => (share * 100).round(),
    null => null,
  };

  /// Whether it's ranked: in everyone's ranking, with enough matchups to be
  /// crowned ([Arena.minMatchups]); in a player's own, voted on at least
  /// once. The others come last, unranked.
  final bool qualified;

  /// Its score as text: "6½ of 8".
  String get record {
    final whole = score.floor();
    final half = score - whole >= 0.5;
    return '${whole == 0 && half ? '' : whole}${half ? '½' : ''} of $matchups';
  }
}

/// A challenger in a ranking of an Arena: everyone's ranking of a decided
/// Arena, or a player's own ([ArenaRanking.mine]); its standing is the one
/// in that ranking.
class ArenaRanked extends ArenaStanding {
  const ArenaRanked({
    required this.card,
    required super.place,
    required super.score,
    required super.matchups,
    super.rating,
    super.opponents,
    this.winnerRarity,
    super.qualified,
    this.promptAuthor,
    this.defaultPrompt = false,
    this.everyone,
    this.mine,
    this.own = false,
  });

  final CharacterCard card;

  /// Who wrote its prompt: the player before its artist. [defaultPrompt]
  /// when they wrote none, so it was drawn from a premade title.
  final Player? promptAuthor;
  final bool defaultPrompt;

  /// The rarity it was crowned with as an Arena winner; null if it wasn't.
  final Rarity? winnerRarity;

  bool get isWinner => winnerRarity != null;

  /// In a player's own ranking: its standing in everyone's, once the Arena
  /// is decided (or revealed); null while that's secret.
  final ArenaStanding? everyone;

  /// In everyone's ranking: its standing in your own, from your votes; null
  /// if it's your drawing ([own]).
  final ArenaStanding? mine;

  /// Whether you drew it (only in everyone's ranking: your own leaves your
  /// drawings out).
  final bool own;
}

/// The latest decided Arena, best first. Or, [mine], your own ranking of
/// it, or of the Arena open this week, from your votes alone.
class ArenaRanking {
  const ArenaRanking({
    required this.week,
    required this.endsOn,
    required this.challengers,
    this.minMatchups = Arena.minMatchups,
    this.mine = false,
  });

  /// Whether it's your own ranking: its challengers' places, ratings and
  /// matchups are from your votes, every one you voted on ranked, your own
  /// drawings left out.
  final bool mine;

  /// The last day of its challengers' week, and of its week of votes.
  final int week;
  final int endsOn;
  final List<ArenaRanked> challengers;

  /// The matchups a challenger needed to be ranked, and crowned (1 in
  /// your own ranking).
  final int minMatchups;

  /// Whether you voted on any of its challengers (in your own ranking).
  bool get voted => challengers.any((c) => c.qualified);

  /// Its winners, by place.
  List<ArenaRanked> get winners => [
    for (final c in challengers)
      if (c.isWinner) c,
  ];
}

/// The week the player stats count (see [PlayerStats]).
enum StatPeriod {
  week('week', 'This week'),
  lastWeek('last-week', 'Last week');

  const StatPeriod(this.key, this.label);

  /// Its name in the API.
  final String key;
  final String label;
}

/// A hurry that hit a player: who sent it, never its message.
class ReceivedHurry {
  const ReceivedHurry({required this.day, required this.date, required this.sender});

  /// The day it hit.
  final int day;

  /// The calendar day it fell on.
  final DateTime date;
  final Player sender;
}

/// What a player's counts of the latest finished week are made of, from
/// [fromDay] to [toDay]: all their fights, the ones [PlayerStatKind.mostWins]
/// counted among them ([countedFights]), and the hurries
/// [PlayerStatKind.mostHurried] counted. The challengers
/// behind [PlayerStatKind.mostBoosted] and [PlayerStatKind.mostPrompted]
/// are the week ranking's own ([WeekRanking]).
class PlayerWeekDetails {
  const PlayerWeekDetails({
    required this.player,
    required this.fromDay,
    required this.toDay,
    this.fights = const [],
    this.hurries = const [],
  });

  final Player player;
  final int fromDay;
  final int toDay;

  /// Every fight they had, picked or by chance, won, lost or given up, by
  /// day.
  final List<FightSetup> fights;

  /// The [fights] [PlayerStatKind.mostWins] counted: the ones they won with
  /// the fighters they picked, and the ones they gave up against an
  /// unwinnable challenger ([FightSetup.countsForGiantSlayer]).
  Iterable<FightSetup> get countedFights => fights.where((f) => f.countsForGiantSlayer);

  /// The hurries that hit them, by day, then in the order they were sent.
  final List<ReceivedHurry> hurries;
}

/// A category of the player stats: every player ranked by it, its first
/// places winning a trophy once the week is over ([StarRewards.weekStat]).
enum PlayerStatKind {
  mostWins(
    'most-wins',
    'Giant Slayer',
    'Fights won, of the ones they picked the fighters for',
    'wins',
  ),
  mostBoosted(
    'most-boosted',
    'Grand Artist',
    'Boost stars the challengers they drew got, in the week of their fight',
    '★',
    secretThisWeek: true,
  ),
  busyStreak(
    'busy-streak',
    'Addict',
    'Days in a row they did every step they could: title, drawing, boost and fight. Starts over every ${StarRewards.addictRoundWeeks} weeks',
    'days',
  ),
  mostHurried('most-hurried', 'Hurry Crew', 'Hurries they received, each once it hit', 'hurries'),
  mostPrompted(
    'most-prompted',
    'Prompt Engineer',
    'Boost stars the challengers drawn from titles they wrote got (not premade ones), in the week of their fight',
    '★',
    secretThisWeek: true,
  );

  const PlayerStatKind(
    this.key,
    this.label,
    this.description,
    this.unit, {
    this.secretThisWeek = false,
  });

  /// Its name in the API.
  final String key;
  final String label;
  final String description;
  final String unit;

  /// Hidden until the week is over: it would tell how strong a drawing is.
  final bool secretThisWeek;

  static PlayerStatKind? byKey(String key) => values.where((k) => k.key == key).firstOrNull;
}

/// A player's value of a stat and their place (tied players share one),
/// both null while the stat is secret; and the [trophies] they won in it.
class PlacedPlayer {
  const PlacedPlayer({
    required this.player,
    required this.value,
    required this.place,
    this.trophies = 0,
  });

  final Player player;
  final int? value;
  final int? place;
  final int trophies;

  /// A first place, worth a trophy once the week is over.
  bool get first => place == 1 && (value ?? 0) > 0;
}

/// A player stat, with every player best first; in roster order while it's
/// [secret].
class PlayerStat {
  const PlayerStat({required this.kind, required this.players, this.secret = false});

  final PlayerStatKind kind;
  final List<PlacedPlayer> players;

  /// Hidden until the week is over: [PlayerStatKind.mostBoosted] and
  /// [PlayerStatKind.mostPrompted] would tell how strong a drawing is.
  final bool secret;

  /// [values] (and the trophies won) ranked best first, then in the order
  /// given; tied players share a place, the next one skips theirs.
  static PlayerStat rank(PlayerStatKind kind, List<(Player, int, int)> values) {
    final sorted = [...values.indexed]
      ..sort((a, b) {
        final byValue = b.$2.$2.compareTo(a.$2.$2);
        return byValue != 0 ? byValue : a.$1.compareTo(b.$1);
      });
    final placed = <PlacedPlayer>[];
    for (final (i, (_, (player, value, trophies))) in sorted.indexed) {
      final place = placed.isNotEmpty && placed.last.value == value ? placed.last.place : i + 1;
      placed.add(PlacedPlayer(player: player, value: value, place: place, trophies: trophies));
    }
    return PlayerStat(kind: kind, players: placed);
  }
}

/// Your Addict streak ([PlayerStatKind.busyStreak]): the days in a row of
/// this round of [StarRewards.addictRoundWeeks] weeks you did every step you
/// could, today once it's done, and your longest one ever on the server.
class AddictStreak {
  const AddictStreak({required this.current, required this.longest, required this.startsOverOn});

  final int current;
  final int longest;

  /// The calendar day the next round starts, a Monday: the streak starts
  /// over then.
  final DateTime startsOverOn;
}

/// The first day of the Addict round [day] falls in: the streak starts
/// over every [StarRewards.addictRoundWeeks] weeks, counted from the launch
/// week, which starts on [launchWeekStart] (day 1, or the Monday before);
/// [weekStart] is the first day of [day]'s week. Day 1 for the first round.
int addictRoundStart(int day, {required int weekStart, required int launchWeekStart}) {
  const roundDays = StarRewards.addictRoundWeeks * 7;
  return max(1, launchWeekStart + (weekStart - launchWeekStart) ~/ roundDays * roundDays);
}

/// How the players did from [fromDay] to [toDay], a category at a time.
/// Once a week is over, each category's first places win a trophy worth
/// [trophyStars], as a gift.
class PlayerStats {
  const PlayerStats({
    required this.period,
    required this.fromDay,
    required this.toDay,
    required this.trophyStars,
    required this.stats,
    this.portrayed = const [],
    this.boostBalance,
    this.boostNextWeek = false,
  });

  final StatPeriod period;
  final int fromDay;
  final int toDay;
  final int trophyStars;
  final List<PlayerStat> stats;

  /// Every player of the roster, with how many of the challengers the week
  /// ranks (fought that week) portray them, drawn so far; without their
  /// stars.
  final List<(Player, int)> portrayed;

  /// This week only: the boost stars given today and why, the ones the
  /// week's challengers are boosted with; on Sunday next week's
  /// ([boostNextWeek]). Null when they're the first week's.
  final BoostBalance? boostBalance;

  /// Whether [boostBalance] is next week's: on Sunday, as the challengers
  /// boosted that day are fought on Monday.
  final bool boostNextWeek;
}

/// How [player]'s portraits did against [against]'s in last week's Arena,
/// and the extra stars that gives their characters against that player this
/// week.
class WinRate {
  const WinRate({
    required this.player,
    required this.against,
    required this.matchups,
    required this.wins,
    required this.voters,
  });

  final Player player;
  final Player against;

  /// The Arena matchups of their portraits that counted, how many [player]
  /// won, and how many voters they came from.
  final int matchups;
  final int wins;
  final int voters;

  /// The wins [matchups] take for extra stars; null if even all of them
  /// don't.
  int? get winsNeeded => WinRates.winsNeeded(matchups);

  int get extraStars => WinRates.extraStars(wins, matchups, voters);
}

/// This week's win rates, from the Arena voted on during the days [fromDay]
/// to [toDay] (on the challengers of the week before them): every pair of
/// players whose portraits met, both ways.
class WeekWinRates {
  const WeekWinRates({required this.fromDay, required this.toDay, required this.rates});

  final int fromDay;
  final int toDay;
  final List<WinRate> rates;

  /// The extra stars [player]'s characters get against [against]'s.
  int extraStars(String player, String against) =>
      rates
          .where((r) => r.player.name == player && r.against.name == against)
          .firstOrNull
          ?.extraStars ??
      0;
}
