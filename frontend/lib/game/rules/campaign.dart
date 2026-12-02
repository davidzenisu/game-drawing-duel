import 'dart:math';

import 'daily_loop.dart';
import 'models.dart';
import 'themes.dart';
import 'upgrades.dart';

/// The campaign: every finished week becomes a world, a gauntlet of one
/// stage per theme against that week's challengers, harder fight by fight
/// and stage by stage: a fight has as many copies of its challenger as its
/// target stars take.
/// In a stage, each hero fights once; a lost fight ends the attempt, and a
/// retry gives every hero back. A world is generated once, when the Arena
/// of its challengers is decided, and never changes after that: its
/// challengers, their stars, its win rates, stage order and names. See
/// `docs/concept/campaign.md`.
abstract final class Campaign {
  /// The fights of the easiest stage, and of the hardest.
  static const minFights = 2;
  static const maxFights = 5;

  /// The stars of the first fight of the easiest stage, and of the boss of
  /// the hardest: every fight's target rises between them ([targetStars]).
  static const firstStars = 10;
  static const lastStars = 15;

  /// The first and last fights' targets of the easiest stage go from
  /// [firstStars] to this, the hardest stage's from this to [lastStars].
  static const easiestBossStars = 12;
  static const hardestFirstStars = 12;

  /// The stars a hero brings at most: a legend's.
  static const maxHeroStars = 4;

  /// The most stars a fight has, copies included: four legends win it
  /// without win rates.
  static const maxStars = FightSetup.maxFighters * maxHeroStars - 1;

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

  /// The stars fight [fight] of [fights] in stage [stage] of [stages] (both
  /// from 0) takes at least: from [firstStars] for the easiest stage's first
  /// fight to [lastStars] for the hardest stage's boss, rising evenly from
  /// fight to fight and from stage to stage.
  static int targetStars(int stage, int stages, int fight, int fights) {
    final s = stages <= 1 ? 0.0 : stage / (stages - 1);
    final first = firstStars + (hardestFirstStars - firstStars) * s;
    final last = easiestBossStars + (lastStars - easiestBossStars) * s;
    final f = fights <= 1 ? 1.0 : fight / (fights - 1);
    return (first + (last - first) * f).round();
  }

  /// [foes], best first, as the fights of stage [stage] of [stages]: each
  /// with enough copies for its target ([targetStars]) but no more than
  /// [maxStars], weakest first, and the hardest last as the boss: the best
  /// one, with more copies if it takes them, else the hardest one.
  static List<CampaignFoe> _fill(List<CampaignFoe> foes, int stage, int stages) {
    final n = foes.length;
    if (n == 0) return const [];
    // The best one gets the highest target, the boss's.
    final filled = [for (final (i, f) in foes.indexed) f.withCopies(targetStars(stage, stages, n - 1 - i, n))];
    var boss = filled.first;
    final others = filled.skip(1).toList()..sort((a, b) => a.stars.compareTo(b.stars));
    final hardest = others.fold(0, (m, f) => max(m, f.stars));
    while (boss.stars < hardest && boss.perCopy * (boss.copies + 1) <= maxStars) {
      boss = boss.withCount(boss.copies + 1);
    }
    if (boss.stars >= hardest) return [...others, boss];
    // Too few stars even so: the hardest fight is the boss.
    return [...others, boss]..sort((a, b) => a.stars.compareTo(b.stars));
  }

  /// Generates the world of the week that ends on [week] (week number
  /// [number]) from its ranked [challengers], leaving out the [crowned]
  /// ones (weekly heroes and Arena winners), with the Arena [ratings] of
  /// its challengers by id (missing: not enough matchups) and the
  /// [winRates] its Arena gave. [seed] picks the names and the twists.
  ///
  /// Every theme is a stage, easiest first: a theme fights its best
  /// challengers, up to its stage's fights; for the fights it has too few
  /// challengers for (all of them without any), it borrows the best ones of
  /// other themes not fought yet (or, once every one is, the best ones
  /// again). A world without any challenger has no stages.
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
    final all = [
      for (final entry in challengers)
        if (!crowned.contains(entry.card.id)) foe(entry),
    ]..sort((a, b) => b.strength.compareTo(a.strength));
    final byTheme = {for (final theme in DailyTheme.values) theme: <CampaignFoe>[]};
    for (final f in all) {
      byTheme[f.card.scenery]!.add(f);
    }
    // The best win-rate stars a challenger can get, against any player.
    int bestWinRate(CampaignFoe f) =>
        winRates.rates.where((r) => r.player.name == f.card.subject).fold(0, (best, r) => max(best, r.extraStars));
    double difficulty(List<CampaignFoe> foes) =>
        foes.fold(0, (sum, f) => sum + f.perCopy + bestWinRate(f)) / foes.length;
    // A theme without challengers counts as an average one.
    final average = all.isEmpty ? 0.0 : difficulty(all);
    double themeDifficulty(DailyTheme t) => byTheme[t]!.isEmpty ? average : difficulty(byTheme[t]!);
    // Easiest theme first; ties in weekday order.
    final themes = all.isEmpty
        ? const <DailyTheme>[]
        : (DailyTheme.values.toList()..sort((a, b) {
            final byDifficulty = themeDifficulty(a).compareTo(themeDifficulty(b));
            return byDifficulty != 0 ? byDifficulty : a.index.compareTo(b.index);
          }));
    final counts = fightCounts(themes.length);
    // The best of each theme, then borrowed ones for the fights a theme
    // has too few challengers for.
    final picked = <DailyTheme, List<CampaignFoe>>{
      for (final (i, t) in themes.indexed) t: byTheme[t]!.take(counts[i]).toList(),
    };
    final fought = {
      for (final foes in picked.values)
        for (final f in foes) f.card.id,
    };
    final spare = [
      for (final f in all)
        if (!fought.contains(f.card.id)) f,
    ];
    for (final (i, t) in themes.indexed) {
      final foes = picked[t]!;
      while (foes.length < counts[i]) {
        // Once every challenger is fought, the best ones come again.
        if (spare.isEmpty) spare.addAll(all.where((f) => !foes.any((b) => b.card.id == f.card.id)));
        if (spare.isEmpty) break;
        foes.add(spare.removeAt(0));
      }
      foes.sort((a, b) => b.strength.compareTo(a.strength));
    }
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
            final fights = _fill(picked[theme]!, i, themes.length);
            final stageNames = names.stages[theme] ?? const [];
            final ids = {for (final f in fights) f.card.id};
            final twists = [
              for (final twist in CampaignTwist.values)
                if (twist.reachable(fights, winRates)) twist,
            ];
            return CampaignStage(
              number: i + 1,
              theme: theme,
              name: stageNames.isEmpty ? theme.label : stageNames[random.nextInt(stageNames.length)],
              fights: fights,
              gallery: [
                for (final f in byTheme[theme]!)
                  if (!ids.contains(f.card.id)) f.entry,
              ],
              twist: twists.isEmpty ? CampaignTwist.mirrorMatch : twists[random.nextInt(twists.length)],
              heroPar: thriftyPar(fights),
            );
          }(),
      ],
    );
  }

  /// The Thrifty medal's heroes for [fights]: as few as legends alone could
  /// win each fight with, and one to spare.
  static int thriftyPar(List<CampaignFoe> fights) =>
      fights.fold(0, (sum, f) => sum + ((f.stars + 1) / maxHeroStars).ceil()) + 1;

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
      challengerCopies: foe.copies,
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

  /// Whether it can be met against [fights] at all, with [rates]: a hero
  /// brings [Campaign.maxHeroStars] at most, plus a win-rate star when its
  /// player has one against the challenger's.
  bool reachable(List<CampaignFoe> fights, WeekWinRates rates) {
    int bonus(CampaignFoe f) => rates.rates.where((r) => r.against.name == f.card.subject && r.extraStars > 0).length;
    int best(CampaignFoe f, int heroes, int heroStars) => heroes * heroStars + min(heroes, bonus(f));
    return switch (this) {
      loneWolf => fights.any((f) => best(f, 1, Campaign.maxHeroStars) > f.stars),
      mirrorMatch => true,
      humbleBeginnings => fights.any((f) => best(f, FightSetup.maxFighters, Rarity.basic.stars) > f.stars),
      winRateWizard => fights.any((f) => bonus(f) >= 2),
      noLegends => fights.every((f) => best(f, FightSetup.maxFighters, Rarity.hero.stars) > f.stars),
    };
  }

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
  const CampaignFoe({required this.entry, required this.rating, required this.arenaStars, this.copies = 1});

  /// It in its week's ranking: its stars, prompt, boosts and fight.
  final RankedChallenger entry;

  /// Its Arena rating; null without enough matchups.
  final double? rating;

  /// Its extra stars as a crowd favourite ([Campaign.arenaStars]).
  final int arenaStars;

  /// How many of it the fight has: enough for its stage's target stars.
  final int copies;

  CharacterCard get card => entry.card;

  /// One copy's stars before win rates: its own, its boost stars and its
  /// Arena stars.
  int get perCopy => entry.stars + arenaStars;

  /// All its copies' stars, before win rates.
  int get stars => perCopy * copies;

  /// It with as many copies as [target] stars take, one at least, but no
  /// more than [Campaign.maxStars] allow.
  CampaignFoe withCopies(int target) {
    final copies = (target / perCopy).ceil();
    return withCount(max(1, perCopy * copies <= Campaign.maxStars ? copies : Campaign.maxStars ~/ perCopy));
  }

  CampaignFoe withCount(int copies) =>
      CampaignFoe(entry: entry, rating: rating, arenaStars: arenaStars, copies: copies);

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
