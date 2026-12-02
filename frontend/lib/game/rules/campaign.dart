import 'dart:math';

import 'daily_loop.dart';
import 'models.dart';
import 'themes.dart';
import 'upgrades.dart';

/// The campaign: every finished week becomes a world, a gauntlet of one
/// stage per theme against that week's challengers, harder stage by stage.
/// In a stage, each hero fights once; a lost fight ends the attempt, and a
/// retry gives every hero back. A world is generated once, when the Arena
/// of its challengers is decided, and never changes after that: its
/// challengers, their stars, its win rates, stage order and names. See
/// `docs/concept/campaign.md`.
abstract final class Campaign {
  /// The fights of the easiest stage, and of the hardest.
  static const minFights = 2;
  static const maxFights = 5;

  /// A stage's par for the Thrifty medal: this many heroes per fight.
  static const heroesPerFight = 2;

  /// What clearing a stage earns, the first time.
  static const stagePulls = 1;

  /// A challenger that beats an average drawing at least this often in the
  /// Arena is a crowd favourite, with these extra stars (best first).
  static const favourites = [(share: 0.85, stars: 2), (share: 0.70, stars: 1)];

  /// The extra stars a challenger with Arena [rating] gets as a crowd
  /// favourite; none without a rating (not enough matchups).
  static int arenaStars(double? rating) {
    if (rating == null) return 0;
    final share = rating / (rating + 1);
    for (final f in favourites) {
      if (share >= f.share) return f.stars;
    }
    return 0;
  }

  /// The fights of each of [stages] stages, easiest first: from [minFights]
  /// up to [maxFights], rising evenly.
  static List<int> fightCounts(int stages) => [
    for (var i = 0; i < stages; i++)
      stages == 1 ? minFights : minFights + ((maxFights - minFights) * i / (stages - 1)).round(),
  ];

  /// Generates the world of the week that ends on [week] (week number
  /// [number]) from its ranked [challengers], leaving out the [crowned]
  /// ones (weekly heroes and Arena winners), with the Arena [ratings] of
  /// its challengers by id (missing: not enough matchups) and the
  /// [winRates] its Arena gave. [seed] picks the names and the twists.
  static CampaignWorld generate({
    required String id,
    required int week,
    required int number,
    required List<RankedChallenger> challengers,
    required Set<String> crowned,
    required Map<String, double> ratings,
    required WeekWinRates winRates,
    CampaignNames names = CampaignNames.defaults,
    int? seed,
  }) {
    final random = Random(seed ?? id.hashCode);
    CampaignFoe foe(RankedChallenger entry) =>
        CampaignFoe(entry: entry, rating: ratings[entry.card.id], arenaStars: arenaStars(ratings[entry.card.id]));
    final byTheme = <DailyTheme, List<CampaignFoe>>{};
    for (final entry in challengers) {
      if (crowned.contains(entry.card.id)) continue;
      byTheme.putIfAbsent(entry.card.scenery, () => []).add(foe(entry));
    }
    // The best win-rate stars a challenger can get, against any player.
    int bestWinRate(CampaignFoe f) =>
        winRates.rates.where((r) => r.player.name == f.card.subject).fold(0, (best, r) => max(best, r.extraStars));
    double difficulty(List<CampaignFoe> foes) => foes.fold(0, (sum, f) => sum + f.stars + bestWinRate(f)) / foes.length;
    // Easiest theme first; ties in weekday order.
    final themes = byTheme.keys.toList()
      ..sort((a, b) {
        final byDifficulty = difficulty(byTheme[a]!).compareTo(difficulty(byTheme[b]!));
        return byDifficulty != 0 ? byDifficulty : a.index.compareTo(b.index);
      });
    final counts = fightCounts(themes.length);
    final worldNames = [...names.worlds]..shuffle(random);
    return CampaignWorld(
      id: id,
      week: week,
      number: number,
      name: worldNames.firstOrNull ?? 'The Unnamed Realm',
      winRates: winRates,
      stages: [
        for (final (i, theme) in themes.indexed)
          () {
            // The best ones are fought, weakest first, the boss last.
            final best = [...byTheme[theme]!]..sort((a, b) => b.strength.compareTo(a.strength));
            final fights = best.take(counts[i]).toList().reversed.toList();
            final stageNames = names.stages[theme] ?? const [];
            return CampaignStage(
              number: i + 1,
              theme: theme,
              name: stageNames.isEmpty ? theme.label : stageNames[random.nextInt(stageNames.length)],
              fights: fights,
              gallery: [for (final f in best.skip(counts[i])) f.entry],
              twist: CampaignTwist.values[random.nextInt(CampaignTwist.values.length)],
              heroPar: heroesPerFight * fights.length,
            );
          }(),
      ],
    );
  }

  /// Why [fighters] can't fight the next fight of [stage] with [progress],
  /// or null if they can.
  static String? problem(CampaignStage stage, StageProgress progress, List<OwnedCard> fighters) {
    if (progress.failed) return 'This attempt is over: try the stage again.';
    if (progress.attempt.length >= stage.fights.length) return 'Every fight of this stage is won.';
    if (fighters.isEmpty || fighters.length > FightSetup.maxFighters) {
      return 'Pick between 1 and ${FightSetup.maxFighters} fighters.';
    }
    final subjects = {for (final o in fighters) o.card.subject};
    if (subjects.length < fighters.length) return 'Pick fighters of different players.';
    if (fighters.any((o) => progress.used.contains(o.card.id))) {
      return 'Each hero fights once per stage.';
    }
    return null;
  }

  /// The fight of [fighters] against [foe] in [world], with its frozen win
  /// rates and [foe]'s Arena stars.
  static FightSetup fight({
    required String id,
    required Player owner,
    required int day,
    required CampaignWorld world,
    required CampaignFoe foe,
    required List<OwnedCard> fighters,
  }) {
    final rates = world.winRates;
    final against = foe.card.subject;
    return FightSetup(
      id: id,
      owner: owner,
      challenger: foe.card,
      fighters: [
        for (final o in fighters) FighterEntry.fromOwned(o, extraStars: rates.extraStars(o.card.subject, against)),
      ],
      day: day,
      boostStars: foe.entry.boostStars,
      challengerExtraStars: fighters.fold(0, (sum, o) => sum + rates.extraStars(against, o.card.subject)),
      arenaStars: foe.arenaStars,
    );
  }

  /// The medals a clear of [stage] with [fights] earns.
  static Set<CampaignMedal> medals(CampaignStage stage, List<FightSetup> fights) => {
    if (fights.every((f) => f.fighterTotal == f.challengerTotal + 1)) CampaignMedal.photoFinish,
    if (stage.twist.met(fights)) CampaignMedal.twist,
    if (fights.fold(0, (sum, f) => sum + f.fighters.length) <= stage.heroPar) CampaignMedal.thrifty,
  };
}

/// The three medals of a stage, each earned once with a clear.
enum CampaignMedal {
  photoFinish(stars: 1),
  twist(stars: 2),
  thrifty(stars: 3);

  const CampaignMedal({required this.stars});

  final int stars;

  String name(CampaignStage stage) => switch (this) {
    photoFinish => 'Photo Finish',
    twist => stage.twist.label,
    thrifty => 'Thrifty',
  };

  String goal(CampaignStage stage) => switch (this) {
    photoFinish => 'Win every fight of the stage by exactly 1 ★.',
    twist => stage.twist.goal,
    thrifty => 'Clear the stage with ${stage.heroPar} heroes or fewer in total.',
  };
}

/// The 2 ★ medal of a stage, picked when its world is generated.
enum CampaignTwist {
  loneWolf(label: 'Lone Wolf', goal: 'Beat a challenger with a single hero.'),
  mirrorMatch(label: 'Mirror Match', goal: 'Beat a challenger with a hero portraying the same player.'),
  humbleBeginnings(label: 'Humble Beginnings', goal: 'Win a fight with basics only.'),
  winRateWizard(label: 'Win-Rate Wizard', goal: 'Get 2 ★ or more from win rates in one fight.'),
  noLegends(label: 'No Legends', goal: 'Clear the stage without a ★★★★ legend.');

  const CampaignTwist({required this.label, required this.goal});

  final String label;
  final String goal;

  /// Whether a clear with [fights] meets it.
  bool met(List<FightSetup> fights) => switch (this) {
    loneWolf => fights.any((f) => f.fighters.length == 1),
    mirrorMatch => fights.any((f) => f.fighters.any((h) => h.card.subject == f.challenger.subject)),
    humbleBeginnings => fights.any((f) => f.fighters.every((h) => h.card.rarity == Rarity.basic)),
    winRateWizard => fights.any((f) => f.fighterExtraStars >= 2),
    noLegends => fights.every((f) => f.fighters.every((h) => h.card.rarity != Rarity.legend)),
  };
}

/// A challenger fought in a campaign stage, as it was when its world was
/// generated.
class CampaignFoe {
  const CampaignFoe({required this.entry, required this.rating, required this.arenaStars});

  /// It in its week's ranking: its stars, prompt, boosts and fight.
  final RankedChallenger entry;

  /// Its Arena rating; null without enough matchups.
  final double? rating;

  /// Its extra stars as a crowd favourite ([Campaign.arenaStars]).
  final int arenaStars;

  CharacterCard get card => entry.card;

  /// Its stars before win rates: its own, its boost stars and its Arena
  /// stars.
  int get stars => entry.stars + arenaStars;

  /// What orders a stage's challengers: its rating, the middle (an average
  /// drawing's) without one.
  double get strength => rating ?? 1;

  /// How often it would beat an average drawing; null without a rating.
  double? get beatsAverage => switch (rating) {
    final r? => r / (r + 1),
    null => null,
  };
}

/// A stage of a world: one theme's best challengers, weakest first, the
/// boss last, and its other challengers to look at.
class CampaignStage {
  const CampaignStage({
    required this.number,
    required this.theme,
    required this.name,
    required this.fights,
    required this.gallery,
    required this.twist,
    required this.heroPar,
  });

  /// Its place in the world, from 1, easiest first.
  final int number;
  final DailyTheme theme;
  final String name;
  final List<CampaignFoe> fights;

  /// The theme's challengers it doesn't fight.
  final List<RankedChallenger> gallery;
  final CampaignTwist twist;

  /// The Thrifty medal's heroes.
  final int heroPar;

  CampaignFoe get boss => fights.last;

  String get title => '$number · ${theme.label}: $name';

  String get bossLine => 'Boss: ${boss.card.subject}, ${boss.card.title}';
}

/// Your progress in a stage.
class StageProgress {
  const StageProgress({this.cleared = false, this.medals = const {}, this.attempt = const []});

  static const none = StageProgress();

  final bool cleared;
  final Set<CampaignMedal> medals;

  /// The fights of the current attempt, in order: all won, but the last
  /// when it was lost ([failed]). Empty before an attempt starts.
  final List<FightSetup> attempt;

  bool get failed => attempt.isNotEmpty && !attempt.last.fightersWin;

  /// The heroes this attempt used.
  Set<String> get used => {
    for (final f in attempt)
      for (final h in f.fighters) h.card.id,
  };
}

/// A world: a finished week's challengers in stages, frozen, with your
/// progress.
class CampaignWorld {
  const CampaignWorld({
    required this.id,
    required this.week,
    required this.number,
    required this.name,
    required this.stages,
    required this.winRates,
    this.progress = const {},
  });

  final String id;

  /// The last day of its challengers' week, and its week number.
  final int week;
  final int number;
  final String name;
  final List<CampaignStage> stages;

  /// The win rates its challengers' Arena gave, frozen.
  final WeekWinRates winRates;

  /// Your progress by stage number; stages missing from it aren't started.
  final Map<int, StageProgress> progress;

  String get title => 'Week $number · $name';

  StageProgress progressOf(CampaignStage stage) => progress[stage.number] ?? StageProgress.none;

  /// A stage opens once the one before it is cleared.
  bool isOpen(CampaignStage stage) => stage.number == 1 || (progress[stage.number - 1]?.cleared ?? false);

  int get stagesCleared => stages.where((s) => progressOf(s).cleared).length;

  int get medalsEarned => stages.fold(0, (sum, s) => sum + progressOf(s).medals.length);

  bool get cleared => stages.isNotEmpty && stagesCleared == stages.length;

  CampaignWorld withProgress(Map<int, StageProgress> progress) => CampaignWorld(
    id: id,
    week: week,
    number: number,
    name: name,
    stages: stages,
    winRates: winRates,
    progress: progress,
  );
}

/// What a campaign fight did: the fight, and once it cleared the stage,
/// what that earned.
class CampaignFightResult {
  const CampaignFightResult({
    required this.world,
    required this.fight,
    this.cleared = false,
    this.pulls = 0,
    this.medals = const {},
  });

  /// The world with your progress after it.
  final CampaignWorld world;
  final FightSetup fight;

  /// Whether it won the stage's last fight.
  final bool cleared;

  /// The pulls of a first clear, and the medals earned for the first time.
  final int pulls;
  final Set<CampaignMedal> medals;

  int get stars => medals.fold(0, (sum, m) => sum + m.stars);
}

/// The funny names worlds and stages are drawn from: premade lists, one per
/// theme for the stages, kept with the game content online.
class CampaignNames {
  const CampaignNames({required this.worlds, required this.stages});

  final List<String> worlds;
  final Map<DailyTheme, List<String>> stages;

  static const defaults = CampaignNames(
    worlds: [
      'The Kingdom of Questionable Snacks',
      'The Realm of Unread Group Chats',
      'The Duchy of Lost Socks',
      'The Empire of Almost Weekend',
      'The Republic of Reply-All',
      'The Land of Five More Minutes',
      'The Shire of Snoozed Alarms',
      'The Principality of Leftover Pizza',
      'The Archipelago of Tangled Earbuds',
      'The Commonwealth of Unfolded Laundry',
    ],
    stages: {
      DailyTheme.forest: [
        'The Mossy Commute',
        'Grove of the Missed Bus',
        'The Squirrel Tax Office',
        'Thicket of Tangled Leashes',
        'The Allotment of Doom',
      ],
      DailyTheme.beach: [
        'Sunburn Shallows',
        'The Sandy Sandwich Dunes',
        'Lagoon of Lost Flip-Flops',
        'The Kiddie Pool Abyss',
        'The Sunbed Reservation Wars',
      ],
      DailyTheme.volcano: [
        'The Simmering Sock Drawer',
        'Mount Burnt Toast',
        'The Sauna of Regret',
        'Caldera of Cold Coffee',
        'The Hot Sauce Gauntlet',
      ],
      DailyTheme.snow: [
        'The Freezer Aisle Expanse',
        'Brain-Freeze Ridge',
        'Glacier of Forgotten Leftovers',
        'The Windshield Wastes',
        'Cold Shower Summit',
      ],
      DailyTheme.jungle: [
        'The Tangled Cable Canopy',
        'The Houseplant Uprising',
        'Swamp of the Sticky Floor',
        'The Steamy Bathroom Rainforest',
        'The Festival Mud Marsh',
      ],
      DailyTheme.space: [
        'The Showroom Maze Nebula',
        'Treadmill Orbit',
        'The Waiting Room Black Hole',
        'The Endless Spin Cycle',
        'The Flat-Pack Asteroid Belt',
      ],
      DailyTheme.castle: [
        'The Blanket Fort Citadel',
        'Hall of the Sunday Roast',
        'The Board Game Dungeon',
        'Throne of the Sofa',
        'Breakfast-in-Bed Keep',
      ],
    },
  );
}
