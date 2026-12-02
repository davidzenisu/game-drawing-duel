import 'dart:math';

import 'daily_loop.dart';
import 'models.dart';
import 'themes.dart';
import 'upgrades.dart';

/// The campaign: every finished week becomes a world, a gauntlet of one
/// stage per theme against that week's challengers, harder stage by stage:
/// more fights, and more stars in all. A fight can have more than one
/// challenger, each standing on its own.
/// In a stage, each hero fights once; a lost fight ends the attempt, and a
/// retry gives every hero back. A world is generated once, when the Arena
/// of its challengers is decided, and never changes after that: its
/// challengers, their stars, its win rates, stage order and names. See
/// `docs/concept/campaign.md`.
abstract final class Campaign {
  /// The fights of the easiest stage, and of the hardest.
  static const minFights = 3;
  static const maxFights = 7;

  /// The stars of all the easiest stage's fights together, at least, and of
  /// the hardest's: every stage's target rises between them
  /// ([stageStars]), and no stage has more than [lastStageStars].
  static const firstStageStars = 10;
  static const lastStageStars = 50;

  /// The stars a hero brings at most: a legend's.
  static const maxHeroStars = 4;

  /// The most stars a fight has: four legends win it without win rates.
  static const maxStars = FightSetup.maxFighters * maxHeroStars - 1;

  /// The most challengers in one fight.
  static const maxChallengers = 3;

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

  /// The stars all fights of stage [stage] of [stages] (from 0) take
  /// together, at least: from [firstStageStars] to [lastStageStars], rising
  /// evenly.
  static int stageStars(int stage, int stages) => stages <= 1
      ? firstStageStars
      : (firstStageStars + (lastStageStars - firstStageStars) * stage / (stages - 1)).round();

  /// Generates the world of the week that ends on [week] (week number
  /// [number]) from its ranked [challengers], leaving out the [crowned]
  /// ones (weekly heroes and Arena winners), with the Arena [ratings] of
  /// its challengers by id (missing: not enough matchups) and the
  /// [winRates] its Arena gave. [seed] picks the names and the twists.
  ///
  /// Every theme is a stage, easiest first, with its [fightCounts] fights:
  /// a fight for each of its best challengers, then for the ones of other
  /// themes no stage has, the least fought first: once every challenger is
  /// in a stage, the same ones come again, never twice in a stage while
  /// others aren't in it. Then, while its fights are short of its
  /// [stageStars], they take more challengers, each its own standee, the
  /// weakest fight first, up to [maxChallengers] and [maxStars] a fight and
  /// [lastStageStars] a stage. A world without any challenger has no
  /// stages.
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
    double difficulty(List<CampaignFoe> foes) => foes.fold(0, (sum, f) => sum + f.stars + bestWinRate(f)) / foes.length;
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

    // How often each challenger is in the world so far, for variety.
    final uses = <String, int>{};
    void use(CampaignFoe f) => uses[f.card.id] = (uses[f.card.id] ?? 0) + 1;
    // Each theme's best first, so none is borrowed before its own stage has
    // it.
    final leads = <DailyTheme, List<CampaignFoe>>{
      for (final (i, t) in themes.indexed) t: byTheme[t]!.take(counts[i]).toList(),
    };
    for (final foes in leads.values) {
      foes.forEach(use);
    }
    final fightsOf = <DailyTheme, List<CampaignFight>>{};
    for (final (i, t) in themes.indexed) {
      final stage = leads[t]!;
      int inStage(CampaignFoe f) => stage.where((s) => s.card.id == f.card.id).length;
      while (stage.length < counts[i]) {
        // The ones in this stage the least, then in the world the least,
        // then the best.
        final next =
            ([...all]..sort((a, b) {
                  final byStage = inStage(a).compareTo(inStage(b));
                  if (byStage != 0) return byStage;
                  final byUses = (uses[a.card.id] ?? 0).compareTo(uses[b.card.id] ?? 0);
                  return byUses != 0 ? byUses : b.strength.compareTo(a.strength);
                }))
                .first;
        stage.add(next);
        use(next);
      }
      final fights = [
        for (final f in stage) CampaignFight([f]),
      ];
      // Short of the stage's stars: more challengers, the weakest fight
      // first, the ones fitting what's missing first.
      final target = stageStars(i, themes.length);
      int total() => fights.fold(0, (sum, f) => sum + f.stars);
      while (total() < target) {
        final missing = target - total();
        final fitting =
            [
              for (final f in all)
                if (total() + f.stars <= lastStageStars) f,
            ]..sort((a, b) {
              final byFit = (a.stars > missing ? 1 : 0).compareTo(b.stars > missing ? 1 : 0);
              if (byFit != 0) return byFit;
              final byUses = (uses[a.card.id] ?? 0).compareTo(uses[b.card.id] ?? 0);
              if (byUses != 0) return byUses;
              return (a.stars - missing).abs().compareTo((b.stars - missing).abs());
            });
        CampaignFight? into;
        CampaignFoe? added;
        for (final candidate in fitting) {
          final room =
              [
                for (final fight in fights)
                  if (fight.foes.length < maxChallengers && fight.stars + candidate.stars <= maxStars) fight,
              ]..sort((a, b) {
                // Not the same challenger twice in a fight, if it can be helped.
                final bySame = (a.has(candidate) ? 1 : 0).compareTo(b.has(candidate) ? 1 : 0);
                return bySame != 0 ? bySame : a.stars.compareTo(b.stars);
              });
          if (room.isNotEmpty) {
            into = room.first;
            added = candidate;
            break;
          }
        }
        if (into == null || added == null) break;
        fights[fights.indexOf(into)] = CampaignFight([...into.foes, added]);
        use(added);
      }
      // Weakest first: the last and hardest is the boss.
      fightsOf[t] = fights..sort((a, b) => a.stars.compareTo(b.stars));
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
            final fights = fightsOf[theme]!;
            final stageNames = names.stages[theme] ?? const [];
            final ids = {
              for (final f in fights)
                for (final foe in f.foes) foe.card.id,
            };
            // A rule its fights can still be won under.
            final rules = [
              for (final rule in CampaignRule.values)
                if (fights.every((f) => f.stars < rule.maxTeamStars)) rule,
            ];
            final rule = rules[random.nextInt(rules.length)];
            final twists = [
              for (final twist in CampaignTwist.values)
                if (twist.reachable(fights, winRates, rule)) twist,
            ];
            // Before every fight but the boss, a risky way: one more
            // challenger, the one in the world the least, for a reward.
            final risky = <CampaignFight?>[
              for (final f in fights.take(fights.length - 1))
                () {
                  if (f.foes.length >= maxChallengers) return null;
                  final cap = min(maxStars, rule.maxTeamStars - 1);
                  final extra =
                      ([
                            for (final c in all)
                              if (f.stars + c.stars <= cap) c,
                          ]..sort((a, b) {
                            final bySame = (f.has(a) ? 1 : 0).compareTo(f.has(b) ? 1 : 0);
                            if (bySame != 0) return bySame;
                            final byUses = (uses[a.card.id] ?? 0).compareTo(uses[b.card.id] ?? 0);
                            return byUses != 0 ? byUses : b.strength.compareTo(a.strength);
                          }))
                          .firstOrNull;
                  if (extra == null) return null;
                  use(extra);
                  return CampaignFight([
                    ...f.foes,
                    extra,
                  ], reward: CampaignReward.values[random.nextInt(CampaignReward.values.length)]);
                }(),
              null,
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
              heroPar: thriftyPar(fights, rule),
              rule: rule,
              risky: risky,
            );
          }(),
      ],
    );
  }

  /// The Thrifty medal's heroes for [fights]: as few as the strongest heroes
  /// under [rule] could win each fight with, and one to spare.
  static int thriftyPar(List<CampaignFight> fights, [CampaignRule? rule]) {
    final best = rule == CampaignRule.tiredLegends ? Rarity.hero.stars : maxHeroStars;
    return fights.fold(0, (sum, f) => sum + ((f.stars + 1) / best).ceil()) + 1;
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
    if (stage.rule == CampaignRule.narrowPass && fighters.length > CampaignRule.narrowPassFighters) {
      return '${CampaignRule.narrowPass.label}: at most ${CampaignRule.narrowPassFighters} heroes a fight.';
    }
    if (stage.rule == CampaignRule.mixedParty && {for (final o in fighters) o.card.rarity}.length < fighters.length) {
      return '${CampaignRule.mixedParty.label}: no two heroes of the same rarity.';
    }
    if (fighters.any((o) => progress.used.contains(o.card.id))) {
      return 'Each hero fights once per stage.';
    }
    return null;
  }

  /// The fight of [fighters] against [fight]'s challengers in [world],
  /// with its frozen win rates and their Arena stars: every hero meets every
  /// challenger, and each side gets its win-rate stars for each meeting.
  static FightSetup fight({
    required String id,
    required Player owner,
    required int day,
    required CampaignWorld world,
    required CampaignFight fight,
    required List<OwnedCard> fighters,
    CampaignRule? rule,
    int rallyStars = 0,
  }) {
    final rates = world.winRates;
    final lead = fight.lead;
    final subjects = [for (final f in fight.foes) f.card.subject];
    // Upside down: each side gets the other's win-rate stars.
    int heroGets(String hero, String foe) =>
        rule == CampaignRule.upsideDown ? rates.extraStars(foe, hero) : rates.extraStars(hero, foe);
    int foeGets(String foe, String hero) =>
        rule == CampaignRule.upsideDown ? rates.extraStars(hero, foe) : rates.extraStars(foe, hero);
    return FightSetup(
      id: id,
      owner: owner,
      challenger: lead.card,
      fighters: [
        for (final o in fighters)
          FighterEntry.fromOwned(
            o,
            extraStars: subjects.fold(0, (sum, s) => sum + heroGets(o.card.subject, s)),
            ruleStars: rule?.heroStars(o.card, subjects) ?? 0,
          ),
      ],
      day: day,
      boostStars: lead.entry.boostStars,
      challengerExtraStars: [
        for (final s in subjects)
          for (final o in fighters) foeGets(s, o.card.subject),
      ].fold(0, (a, b) => a + b),
      rallyStars: rallyStars,
      arenaStars: lead.arenaStars,
      companions: [for (final f in fight.foes.skip(1)) f.card],
      companionStarList: [for (final f in fight.foes.skip(1)) f.stars],
      campaign: true,
    );
  }

  /// The medals a clear of [stage] with [fights] earns.
  static Set<CampaignMedal> medals(CampaignStage stage, List<FightSetup> fights) => {
    if (fights.every((f) => f.fighterTotal == f.challengerTotal + 1)) CampaignMedal.photoFinish,
    if (stage.twist.met(fights)) CampaignMedal.twist,
    if (fights.fold(0, (sum, f) => sum + f.fighters.length) <= stage.heroPar) CampaignMedal.thrifty,
  };
}

/// A stage's rule card: it changes how heroes count in all its fights.
enum CampaignRule {
  basicsDouble(label: 'Basics count double', description: 'Basic heroes bring 2 ★.', maxTeamStars: 16),
  tiredLegends(label: 'Tired legends', description: 'Legends bring 2 ★ fewer.', maxTeamStars: 12),
  mixedParty(label: 'Mixed party', description: 'No two heroes of the same rarity in a team.', maxTeamStars: 10),
  narrowPass(label: 'Narrow pass', description: 'At most 3 heroes a fight.', maxTeamStars: 12),
  homeCrowd(
    label: 'Home crowd',
    description: 'A hero portraying a player of the fight brings 2 ★ more.',
    maxTeamStars: 16,
  ),
  upsideDown(label: 'Upside down', description: 'Win rates switch sides.', maxTeamStars: 16);

  const CampaignRule({required this.label, required this.description, required this.maxTeamStars});

  final String label;
  final String description;

  /// The most stars a team brings under it without win rates: a stage only
  /// gets it if every fight has fewer.
  final int maxTeamStars;

  /// The heroes a fight takes at most under [narrowPass].
  static const narrowPassFighters = 3;

  /// The stars it gives [hero] (or takes, below 0) against challengers
  /// portraying [subjects].
  int heroStars(CharacterCard hero, List<String> subjects) => switch (this) {
    basicsDouble => hero.rarity == Rarity.basic ? Rarity.basic.stars : 0,
    tiredLegends => hero.rarity == Rarity.legend ? -2 : 0,
    homeCrowd => subjects.contains(hero.subject) ? 2 : 0,
    mixedParty || narrowPass || upsideDown => 0,
  };
}

/// What a risky fight earns when it's won.
enum CampaignReward {
  rally(label: 'Rally', description: '+2 ★ for your team in the boss fight.'),
  secondWind(label: 'Second wind', description: 'Its heroes can fight again in this stage.');

  const CampaignReward({required this.label, required this.description});

  final String label;
  final String description;

  /// The stars a rally adds to the boss fight.
  static const rallyStars = 2;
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
  bool reachable(List<CampaignFight> fights, WeekWinRates rates, [CampaignRule? rule]) {
    final heroes = rule == CampaignRule.narrowPass ? CampaignRule.narrowPassFighters : FightSetup.maxFighters;
    final basic = Rarity.basic.stars + (rule == CampaignRule.basicsDouble ? Rarity.basic.stars : 0);
    final legend = Campaign.maxHeroStars - (rule == CampaignRule.tiredLegends ? 2 : 0);
    final mixed = rule == CampaignRule.mixedParty;
    int bonus(CampaignFight f) => {
      for (final foe in f.foes)
        for (final r in rates.rates)
          if (r.against.name == foe.card.subject && r.extraStars > 0) r.player.name,
    }.length;
    int best(CampaignFight f, int heroes, int heroStars) => heroes * heroStars + min(heroes, bonus(f));
    return switch (this) {
      loneWolf => fights.any((f) => best(f, 1, max(legend, Rarity.hero.stars)) > f.stars),
      mirrorMatch => true,
      humbleBeginnings => fights.any((f) => best(f, mixed ? 1 : heroes, basic) > f.stars),
      winRateWizard => rule != CampaignRule.upsideDown && fights.any((f) => bonus(f) >= 2),
      noLegends => fights.every(
        (f) =>
            (mixed
                ? Rarity.hero.stars + Rarity.adventurer.stars + basic + min(3, bonus(f))
                : best(f, heroes, Rarity.hero.stars)) >
            f.stars,
      ),
    };
  }

  /// Whether a clear with [fights] meets it.
  bool met(List<FightSetup> fights) => switch (this) {
    loneWolf => fights.any((f) => f.fighters.length == 1),
    mirrorMatch => fights.any(
      (f) => f.fighters.any((h) => [f.challenger, ...f.companions].any((c) => c.subject == h.card.subject)),
    ),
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

  /// What orders a theme's challengers: its rating, the middle (an average
  /// drawing's) without one.
  double get strength => rating ?? 1;

  /// How often it would beat an average drawing; null without a rating.
  double? get beatsAverage => switch (rating) {
    final r? => r / (r + 1),
    null => null,
  };
}

/// A fight of a campaign stage: one challenger, its [lead], or more when
/// the stage needed more stars, each standing on its own (the same one can
/// be there twice).
class CampaignFight {
  const CampaignFight(this.foes, {this.reward}) : assert(foes.length > 0);

  final List<CampaignFoe> foes;

  /// What winning it earns, for a risky fight; null for a steady one.
  final CampaignReward? reward;

  CampaignFoe get lead => foes.first;

  /// All its challengers' stars, before win rates.
  int get stars => foes.fold(0, (sum, f) => sum + f.stars);

  /// Who it shows: "Sam", "Sam & Kim", "Sam, Kim & Jo".
  String get names {
    final all = [for (final f in foes) f.card.subject];
    return all.length == 1 ? all.single : '${all.take(all.length - 1).join(', ')} & ${all.last}';
  }

  bool has(CampaignFoe foe) => foes.any((f) => f.card.id == foe.card.id);
}

/// A stage of a world: its fights, weakest first, the hardest last as the
/// boss, and its theme's other challengers to look at.
class CampaignStage {
  const CampaignStage({
    required this.number,
    required this.theme,
    required this.name,
    required this.fights,
    required this.gallery,
    required this.twist,
    required this.heroPar,
    this.rule,
    this.risky = const [],
  });

  /// Its place in the world, from 1, easiest first.
  final int number;
  final DailyTheme theme;
  final String name;
  final List<CampaignFight> fights;

  /// The theme's challengers it doesn't fight.
  final List<RankedChallenger> gallery;
  final CampaignTwist twist;

  /// The Thrifty medal's heroes.
  final int heroPar;

  /// Its rule card, which changes how heroes count.
  final CampaignRule? rule;

  /// The risky way before each of [fights], at the same index: one more
  /// challenger for a reward; null where there's none (always before the
  /// boss). [fights] are the steady ways.
  final List<CampaignFight?> risky;

  /// The risky way before fight [index], if any.
  CampaignFight? riskyAt(int index) => index < risky.length ? risky[index] : null;

  /// Fight [index] the steady way, or the [risky] one.
  CampaignFight fightAt(int index, {bool risky = false}) => risky ? riskyAt(index) ?? fights[index] : fights[index];

  CampaignFight get boss => fights.last;

  String get title => '$number · ${theme.label}: $name';

  String get bossLine =>
      'Boss: ${boss.lead.card.subject}, ${boss.lead.card.title}'
      '${boss.foes.length > 1 ? ' (+${boss.foes.length - 1})' : ''}';
}

/// Your progress in a stage.
class StageProgress {
  const StageProgress({this.cleared = false, this.medals = const {}, this.attempt = const [], this.rewards = const []});

  static const none = StageProgress();

  final bool cleared;
  final Set<CampaignMedal> medals;

  /// The fights of the current attempt, in order: all won, but the last
  /// when it was lost ([failed]). Empty before an attempt starts.
  final List<FightSetup> attempt;

  /// The reward of each fight of [attempt] taken the risky way, at the same
  /// index; null for the steady ones.
  final List<CampaignReward?> rewards;

  bool get failed => attempt.isNotEmpty && !attempt.last.fightersWin;

  CampaignReward? _rewardAt(int i) => i < rewards.length ? rewards[i] : null;

  /// The heroes this attempt used: all but the ones of a won risky fight
  /// with a second wind.
  Set<String> get used => {
    for (final (i, f) in attempt.indexed)
      if (!(f.fightersWin && _rewardAt(i) == CampaignReward.secondWind))
        for (final h in f.fighters) h.card.id,
  };

  /// The stars this attempt rallied for the boss.
  int get rallyStars => [
    for (final (i, f) in attempt.indexed)
      if (f.fightersWin && _rewardAt(i) == CampaignReward.rally) CampaignReward.rallyStars,
  ].fold(0, (a, b) => a + b);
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
