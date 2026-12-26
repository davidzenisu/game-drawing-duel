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

  /// The most different drawings of one player in a stage; one of them can
  /// come again.
  static const maxDrawingsPerPlayer = 3;

  /// What clearing a stage earns, the first time.
  static const stagePulls = 1;

  /// What a player's first clear of a stage with a supporting hero gives
  /// the hero's owner, as a gift.
  static const supportStars = 1;

  /// A world's crowd favourites: its rated challengers in the top this
  /// percent of them by their Arena rating get these extra stars (best
  /// first).
  static const favourites = [(percent: 10, stars: 2), (percent: 30, stars: 1)];

  /// The extra stars each of a world's challengers gets as a crowd
  /// favourite, from their Arena [ratings], in the same order: the top
  /// [favourites] percent of the rated ones (rounded to the nearest
  /// challenger, a half up), by rating, ties in their order. None without a
  /// rating (not enough matchups), and never fewer than none.
  static List<int> arenaStars(List<double?> ratings) {
    final rated = [
      for (final (i, r) in ratings.indexed)
        if (r != null) i,
    ];
    // A stable sort: ties keep their order.
    final ranked = [for (final (order, i) in rated.indexed) (order: order, i: i)]
      ..sort((a, b) {
        final byRating = ratings[b.i]!.compareTo(ratings[a.i]!);
        return byRating != 0 ? byRating : a.order.compareTo(b.order);
      });
    final result = List.filled(ratings.length, 0);
    for (final f in favourites.reversed) {
      for (final r in ranked.take((rated.length * f.percent / 100 + 0.5).floor())) {
        result[r.i] = f.stars;
      }
    }
    return result;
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
  /// Every theme of [themes] (the themes of the days its week had fights;
  /// season 1's seven by default) is a stage, easiest first, with its
  /// [fightCounts] fights:
  /// a fight for each of its best challengers, then for the ones of other
  /// themes no stage has, the least fought first: once every challenger is
  /// in a stage, the same ones come again, never twice in a stage while
  /// others aren't in it. Then, while its fights are short of its
  /// [stageStars], they take more challengers, each its own standee, the
  /// weakest fight first, up to [maxChallengers] and [maxStars] a fight and
  /// [lastStageStars] a stage. A world without any challenger has no
  /// stages.
  /// How many more stars win rates give a challenger of each player's
  /// against a full team ([FightSetup.maxFighters] heroes) than its heroes get
  /// against it, on average, by player name: every hero meets every
  /// challenger, so it's the win-rate stars the player's portraits get
  /// against each other player's, less the ones each other player's get
  /// against theirs, averaged over every player of [rates] and taken for each
  /// hero of a full team.
  static Map<String, double> netWinRates(List<WinRate> rates) {
    final players = {
      for (final r in rates) ...[r.player.name, r.against.name],
    };
    final net = {for (final p in players) p: 0};
    for (final r in rates) {
      net[r.player.name] = net[r.player.name]! + r.extraStars;
      net[r.against.name] = net[r.against.name]! - r.extraStars;
    }
    return {
      for (final MapEntry(:key, :value) in net.entries)
        key: FightSetup.maxFighters * value / players.length,
    };
  }

  /// How hard [foe] is to beat: its stars before win rates and its player's
  /// net win-rate stars ([netWinRates]).
  static double effectiveStars(CampaignFoe foe, Map<String, double> net) =>
      foe.stars + (net[foe.card.subject] ?? 0);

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
    List<DailyTheme>? themes,
    CharacterCard? presenter,
  }) {
    final random = Random(seed ?? id.hashCode);
    final uncrowned = [
      for (final entry in challengers)
        if (!crowned.contains(entry.card.id)) entry,
    ];
    // Its crowd favourites, by rank among its challengers.
    final favourite = arenaStars([for (final e in uncrowned) ratings[e.card.id]]);
    final all = [
      for (final (i, entry) in uncrowned.indexed)
        CampaignFoe(entry: entry, rating: ratings[entry.card.id], arenaStars: favourite[i]),
    ]..sort((a, b) => b.strength.compareTo(a.strength));
    final byTheme = {for (final theme in DailyTheme.values) theme: <CampaignFoe>[]};
    for (final f in all) {
      byTheme[f.card.scenery]!.add(f);
    }
    // How hard each is to beat, win rates in: see [effectiveStars].
    final net = netWinRates(winRates.rates);
    double effective(List<CampaignFoe> foes) =>
        foes.fold(0.0, (sum, f) => sum + effectiveStars(f, net));
    double fightEffective(CampaignFight fight) => effective(fight.foes);
    double difficulty(List<CampaignFoe> foes) => effective(foes) / foes.length;
    // A theme without challengers counts as an average one.
    final average = all.isEmpty ? 0.0 : difficulty(all);
    double themeDifficulty(DailyTheme t) => byTheme[t]!.isEmpty ? average : difficulty(byTheme[t]!);
    // Easiest theme first; ties in weekday order.
    final stageThemes = all.isEmpty
        ? const <DailyTheme>[]
        : ((themes ?? DailyTheme.seasons.first).toList()..sort((a, b) {
            final byDifficulty = themeDifficulty(a).compareTo(themeDifficulty(b));
            return byDifficulty != 0 ? byDifficulty : a.index.compareTo(b.index);
          }));
    final counts = fightCounts(stageThemes.length);

    // How often each challenger is in the world so far, for variety.
    final uses = <String, int>{};
    void use(CampaignFoe f) => uses[f.card.id] = (uses[f.card.id] ?? 0) + 1;
    // Each theme's best first, so none is borrowed before its own stage has
    // it.
    // Whether [f] can join [stage]'s challengers: its player has fewer than
    // [maxDrawingsPerPlayer] other drawings in it.
    bool allowed(Iterable<CampaignFoe> stage, CampaignFoe f) {
      final drawings = {
        for (final s in stage)
          if (s.card.subject == f.card.subject) s.card.id,
      };
      return drawings.contains(f.card.id) || drawings.length < maxDrawingsPerPlayer;
    }

    final leads = <DailyTheme, List<CampaignFoe>>{
      for (final (i, t) in stageThemes.indexed)
        t: byTheme[t]!.fold(
          <CampaignFoe>[],
          (group, f) => group.length < counts[i] && allowed(group, f) ? (group..add(f)) : group,
        ),
    };
    for (final foes in leads.values) {
      foes.forEach(use);
    }
    final fightsOf = <DailyTheme, List<CampaignFight>>{};
    for (final (i, t) in stageThemes.indexed) {
      final stage = leads[t]!;
      int inStage(CampaignFoe f) => stage.where((s) => s.card.id == f.card.id).length;
      while (stage.length < counts[i]) {
        // The ones in this stage the least, then in the world the least,
        // then the best.
        final next =
            ([...all.where((f) => allowed(stage, f))]..sort((a, b) {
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
      // Effective stars count towards the target, stars before win rates
      // towards the limits, so a fight stays winnable.
      final target = stageStars(i, stageThemes.length);
      int total() => fights.fold(0, (sum, f) => sum + f.stars);
      double totalEffective() => fights.fold(0.0, (sum, f) => sum + fightEffective(f));
      while (totalEffective() < target) {
        final missing = target - totalEffective();
        final fitting =
            [
              for (final f in all)
                if (total() + f.stars <= lastStageStars &&
                    allowed([for (final fight in fights) ...fight.foes], f))
                  f,
            ]..sort((a, b) {
              final ea = effectiveStars(a, net), eb = effectiveStars(b, net);
              final byFit = (ea > missing ? 1 : 0).compareTo(eb > missing ? 1 : 0);
              if (byFit != 0) return byFit;
              final byUses = (uses[a.card.id] ?? 0).compareTo(uses[b.card.id] ?? 0);
              if (byUses != 0) return byUses;
              return (ea - missing).abs().compareTo((eb - missing).abs());
            });
        CampaignFight? into;
        CampaignFoe? added;
        for (final candidate in fitting) {
          final room =
              [
                for (final fight in fights)
                  if (fight.foes.length < maxChallengers &&
                      fight.stars + candidate.stars <= maxStars)
                    fight,
              ]..sort((a, b) {
                // Not the same challenger twice in a fight, if it can be helped.
                final bySame = (a.has(candidate) ? 1 : 0).compareTo(b.has(candidate) ? 1 : 0);
                return bySame != 0 ? bySame : fightEffective(a).compareTo(fightEffective(b));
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
      // The boss leads the first fight: the stage's top-rated challenger,
      // last. The others weakest first, win rates in.
      fightsOf[t] = [
        ...fights.skip(1).toList()..sort((a, b) {
          final byEffective = fightEffective(a).compareTo(fightEffective(b));
          return byEffective != 0 ? byEffective : a.stars.compareTo(b.stars);
        }),
        fights.first,
      ];
    }

    final worldNames = [...names.worlds]..shuffle(random);
    return CampaignWorld(
      id: id,
      week: week,
      number: number,
      name: worldNames.firstOrNull ?? 'The Unnamed Realm',
      winRates: winRates,
      presenter: presenter,
      stages: [
        for (final (i, theme) in stageThemes.indexed)
          () {
            final fights = fightsOf[theme]!;
            final stageNames = names.stages[theme] ?? const [];
            final ids = {
              for (final f in fights)
                for (final foe in f.foes) foe.card.id,
            };
            // A boss ability its boss can still be beaten under.
            final abilities = [
              for (final ability in CampaignAbility.values)
                if (fights.last.stars <= ability.maxBossStars) ability,
            ];
            final ability = abilities[random.nextInt(abilities.length)];
            final twists = [
              for (final twist in CampaignTwist.values)
                if (twist.reachable(fights, winRates, ability: ability)) twist,
            ];
            return CampaignStage(
              number: i + 1,
              theme: theme,
              name: stageNames.isEmpty
                  ? theme.label
                  : stageNames[random.nextInt(stageNames.length)],
              fights: fights,
              gallery: [
                for (final f in byTheme[theme]!)
                  if (!ids.contains(f.card.id)) f.entry,
              ],
              twist: twists.isEmpty ? CampaignTwist.rainbow : twists[random.nextInt(twists.length)],
              heroPar: thriftyPar(fights, ability),
              ability: ability,
            );
          }(),
      ],
    );
  }

  /// The Thrifty medal's heroes for [fights]: as few as legends alone could
  /// win each fight with (the boss's [ability] counted in), and one to spare.
  static int thriftyPar(List<CampaignFight> fights, [CampaignAbility? ability]) =>
      [
        for (final (i, f) in fights.indexed)
          ((f.stars + 1 + (i == fights.length - 1 ? ability?.parStars ?? 0 : 0)) / maxHeroStars)
              .ceil(),
      ].fold(0, (a, b) => a + b) +
      1;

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
    final challengers = {
      for (final f in stage.fights[progress.attempt.length].foes) f.card.subject,
    };
    if (subjects.any(challengers.contains)) {
      return "Pick fighters of other players than the challengers'.";
    }
    if (fighters.any((o) => progress.used.contains(o.card.id))) {
      return 'Each hero fights once per stage.';
    }
    return null;
  }

  /// The fight of [fighters] against [fight]'s challengers in [world],
  /// with its frozen win rates and their Arena stars: every hero meets every
  /// challenger, and each side gets its win-rate stars for each meeting.
  /// A boss fight has its boss's [ability].
  static FightSetup fight({
    required String id,
    required Player owner,
    required int day,
    required CampaignWorld world,
    required CampaignFight fight,
    required List<OwnedCard> fighters,
    CampaignAbility? ability,
  }) {
    final rates = world.winRates;
    final lead = fight.lead;
    final subjects = [for (final f in fight.foes) f.card.subject];
    // Giant slayer: the strongest hero (the first of the rarest) doesn't
    // count, nor meet anyone.
    final ignored = ability == CampaignAbility.giantSlayer && fighters.isNotEmpty
        ? fighters.reduce((a, b) => b.card.rarity.stars > a.card.rarity.stars ? b : a)
        : null;
    int heroGets(OwnedCard o) => ability == CampaignAbility.shield || identical(o, ignored)
        ? 0
        : subjects.fold(0, (sum, s) => sum + rates.extraStars(o.card.subject, s));
    final challengerExtra = [
      for (final s in subjects)
        for (final o in fighters)
          if (!identical(o, ignored)) rates.extraStars(s, o.card.subject),
    ].fold(0, (a, b) => a + b);
    return FightSetup(
      id: id,
      owner: owner,
      challenger: lead.card,
      fighters: [
        for (final o in fighters)
          FighterEntry.fromOwned(
            o,
            extraStars: heroGets(o),
            abilityStars: identical(o, ignored) ? -o.card.rarity.stars : 0,
          ),
      ],
      day: day,
      boostStars: lead.starParts.boost,
      challengerExtraStars: challengerExtra,
      arenaStars: lead.starParts.arena,
      companions: [for (final f in fight.foes.skip(1)) f.card],
      companionStarList: [for (final f in fight.foes.skip(1)) f.starParts],
      campaign: true,
      // Rival: its win-rate stars once more.
      bossAbilityStars: ability == CampaignAbility.rival
          ? challengerExtra
          : ability?.bossStars(fighters, subjects) ?? 0,
    );
  }

  /// The medals a clear of [stage] with [fights] earns.
  static Set<CampaignMedal> medals(CampaignStage stage, List<FightSetup> fights) => {
    if (fights.every((f) => f.fighterTotal == f.challengerTotal + 1)) CampaignMedal.photoFinish,
    if (stage.twist.met(fights)) CampaignMedal.twist,
    if (fights.fold(0, (sum, f) => sum + f.fighters.length) <= stage.heroPar) CampaignMedal.thrifty,
  };
}

/// A stage boss's ability: it changes its fight, the last of the stage.
enum CampaignAbility {
  giantSlayer(
    label: 'Giant slayer',
    description: 'Ignores your strongest hero.',
    maxBossStars: 11,
    parStars: 4,
  ),
  mimic(
    label: 'Mimic',
    description: 'Copies the stars of your weakest hero.',
    maxBossStars: 11,
    parStars: 4,
  ),
  crowd(label: 'Crowd', description: '+1 ★ for each hero you send.', maxBossStars: 11, parStars: 4),
  legendHunter(
    label: 'Legend hunter',
    description: '+2 ★ for each legend you send.',
    maxBossStars: 11,
    parStars: 0,
  ),
  shield(
    label: 'Shield',
    description: "Your heroes' win-rate stars don't count against it.",
    maxBossStars: 15,
    parStars: 0,
  ),
  rival(
    label: 'Rival',
    description: 'Its win-rate stars count double.',
    maxBossStars: 15,
    parStars: 0,
  );

  const CampaignAbility({
    required this.label,
    required this.description,
    required this.maxBossStars,
    required this.parStars,
  });

  final String label;
  final String description;

  /// The most stars a boss with it has, so four heroes can still beat it
  /// without win rates: a stage's boss only gets it with no more.
  final int maxBossStars;

  /// The stars it adds to the boss for the Thrifty medal's par.
  final int parStars;

  /// The stars it gives the boss against [fighters], in a fight against
  /// challengers portraying [subjects]. Rival's (its win-rate stars once
  /// more) are counted in [Campaign.fight], which has the win rates.
  int bossStars(List<OwnedCard> fighters, List<String> subjects) => switch (this) {
    mimic => fighters.isEmpty ? 0 : fighters.map((o) => o.card.rarity.stars).reduce(min),
    crowd => fighters.length,
    legendHunter => 2 * fighters.where((o) => o.card.rarity == Rarity.legend).length,
    giantSlayer || shield || rival => 0,
  };

  /// What it changes for [hero] alone, whatever the rest of the team: the
  /// stars the boss gets for it, as a loss for the hero; [theirs] are the
  /// win-rate stars the challengers get against it.
  int heroStars(CharacterCard hero, {required int theirs}) => switch (this) {
    crowd => -1,
    legendHunter => hero.rarity == Rarity.legend ? -2 : 0,
    rival => -theirs,
    giantSlayer || mimic || shield => 0,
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
  rainbow(label: 'Rainbow', goal: 'Clear the stage with heroes of all four rarities.'),
  humbleBeginnings(label: 'Humble Beginnings', goal: 'Win a fight with basics only.'),
  winRateWizard(label: 'Win-Rate Wizard', goal: 'Get 2 ★ or more from win rates in one fight.'),
  noLegends(label: 'No Legends', goal: 'Clear the stage without a ★★★★ legend.');

  const CampaignTwist({required this.label, required this.goal});

  final String label;
  final String goal;

  /// Whether it can be met against [fights] at all, the last one the
  /// boss's with its [ability]: the best team the twist allows, of one
  /// rarity, wins a fight when its stars, plus a win-rate star for each hero
  /// whose player has one against a challenger's (none of the challengers'
  /// players), beat the fight's and what the ability gives the boss against
  /// it.
  bool reachable(List<CampaignFight> fights, WeekWinRates rates, {CampaignAbility? ability}) {
    int bonus(CampaignFight f) {
      final subjects = {for (final foe in f.foes) foe.card.subject};
      return {
        for (final r in rates.rates)
          if (subjects.contains(r.against.name) &&
              !subjects.contains(r.player.name) &&
              r.extraStars > 0)
            r.player.name,
      }.length;
    }

    bool wins(int i, int heroes, Iterable<Rarity> rarities) {
      final f = fights[i];
      final boss = i == fights.length - 1 ? ability : null;
      // Giant slayer ignores one of them; Shield their win rates.
      final counted = boss == CampaignAbility.giantSlayer ? heroes - 1 : heroes;
      final extra = boss == CampaignAbility.shield ? 0 : min(counted, bonus(f));
      int against(Rarity rarity) =>
          f.stars +
          switch (boss) {
            CampaignAbility.mimic => rarity.stars,
            CampaignAbility.crowd => heroes,
            CampaignAbility.legendHunter => rarity == Rarity.legend ? 2 * heroes : 0,
            _ => 0,
          };
      return rarities.any((r) => counted * r.stars + extra > against(r));
    }

    final every = List.generate(fights.length, (i) => i);
    return switch (this) {
      loneWolf => every.any((i) => wins(i, 1, Rarity.values)),
      // A stage has 3 fights at least, for up to 4 heroes each.
      rainbow => true,
      humbleBeginnings => every.any((i) => wins(i, FightSetup.maxFighters, [Rarity.basic])),
      // Heroes' win-rate stars don't count against a Shield boss.
      winRateWizard => every.any(
        (i) =>
            bonus(fights[i]) >= 2 && !(i == fights.length - 1 && ability == CampaignAbility.shield),
      ),
      noLegends => every.every(
        (i) => wins(i, FightSetup.maxFighters, Rarity.values.where((r) => r != Rarity.legend)),
      ),
    };
  }

  /// Whether a clear with [fights] meets it.
  bool met(List<FightSetup> fights) => switch (this) {
    loneWolf => fights.any((f) => f.fighters.length == 1),
    rainbow =>
      {for (final f in fights) ...f.fighters.map((h) => h.card.rarity)}.length ==
          Rarity.values.length,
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
  /// stars, at most [Campaign.maxStars], so even a challenger boosted past
  /// it can be a boss that four legends beat.
  int get stars => starParts.total;

  /// The same, by where they come from, for its nameplate: past
  /// [Campaign.maxStars], its Arena stars give way first, then its boost
  /// stars.
  ChallengerStars get starParts {
    final boost = min(entry.boostStars, Campaign.maxStars - Stars.challengerBase);
    return ChallengerStars(
      boost: boost,
      arena: min(arenaStars, Campaign.maxStars - Stars.challengerBase - boost),
    );
  }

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
  const CampaignFight(this.foes) : assert(foes.length > 0);

  final List<CampaignFoe> foes;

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
    this.ability,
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

  /// Its boss's ability, which changes the boss fight.
  final CampaignAbility? ability;

  CampaignFight get boss => fights.last;

  /// Its boss's nameplate in its place: "Kim, Ranger of the Dog Park in
  /// The Blanket Fort Citadel".
  String get title => '${boss.lead.card.subject}, ${boss.lead.card.title} in $name';

  String get subtitle => 'Stage $number · ${theme.label}';
}

/// A player's shared hero: one of their heroes, with their upgrades,
/// which the other players can borrow as a supporting hero for a stage.
/// [owned]: whether you own a copy of it already, so can't borrow it.
class SharedHero {
  const SharedHero({required this.owner, required this.hero, this.owned = false});

  final Player owner;
  final OwnedCard hero;
  final bool owned;
}

/// Who shares which hero in the campaign: the one you share ([yours], null
/// for none) and the other players' ([others]), by roster order.
class CampaignSharing {
  const CampaignSharing({this.yours, this.others = const []});

  static const none = CampaignSharing();

  final SharedHero? yours;
  final List<SharedHero> others;
}

/// Your progress in a stage.
class StageProgress {
  const StageProgress({
    this.cleared = false,
    this.medals = const {},
    this.attempt = const [],
    this.support,
  });

  static const none = StageProgress();

  final bool cleared;
  final Set<CampaignMedal> medals;

  /// The fights of the current attempt, in order: all won, but the last
  /// when it was lost ([failed]). Empty before an attempt starts.
  final List<FightSetup> attempt;

  /// The supporting hero borrowed for the current attempt, locked in as it
  /// was when picked; null without one. It fights as one of yours.
  final SharedHero? support;

  bool get failed => attempt.isNotEmpty && !attempt.last.fightersWin;

  /// Whether the stage's card pack is won: a single one, for earning all
  /// three of its medals (none for one or two).
  bool get cardPackWon => medals.length == CampaignMedal.values.length;

  /// A supporting hero can be picked, or changed, before the attempt's
  /// first fight.
  bool get canPickSupport => attempt.isEmpty;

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
    this.presenter,
    this.progress = const {},
  });

  final String id;

  /// The week's first Arena winner, who presents it in its [title]; null
  /// without one.
  final CharacterCard? presenter;

  /// The last day of its challengers' week, and its week number.
  final int week;
  final int number;
  final String name;
  final List<CampaignStage> stages;

  /// The win rates its challengers' Arena gave, frozen.
  final WeekWinRates winRates;

  /// Your progress by stage number; stages missing from it aren't started.
  final Map<int, StageProgress> progress;

  /// "Sam presents: The Realm of Unread Group Chats with Baron of The Lunch
  /// Table"; just its name without an Arena winner.
  String get title => switch (presenter) {
    final p? => '${p.subject} presents: $name with ${p.title}',
    null => name,
  };

  String get subtitle => 'Week $number';

  StageProgress progressOf(CampaignStage stage) => progress[stage.number] ?? StageProgress.none;

  /// A stage opens once the one before it is cleared.
  bool isOpen(CampaignStage stage) =>
      stage.number == 1 || (progress[stage.number - 1]?.cleared ?? false);

  int get stagesCleared => stages.where((s) => progressOf(s).cleared).length;

  int get medalsEarned => stages.fold(0, (sum, s) => sum + progressOf(s).medals.length);

  /// The stages whose card pack is won: one per stage, for all three medals.
  int get cardPacksWon => stages.where((s) => progressOf(s).cardPackWon).length;

  bool get cleared => stages.isNotEmpty && stagesCleared == stages.length;

  CampaignWorld withProgress(Map<int, StageProgress> progress) => CampaignWorld(
    id: id,
    week: week,
    number: number,
    name: name,
    stages: stages,
    winRates: winRates,
    presenter: presenter,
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
    this.cardPack = false,
  });

  /// The world with your progress after it.
  final CampaignWorld world;
  final FightSetup fight;

  /// Whether it won the stage's last fight.
  final bool cleared;

  /// The pulls of a first clear, and the medals earned for the first time.
  final int pulls;
  final Set<CampaignMedal> medals;

  /// Whether it earned the last of the stage's three medals, which gives the
  /// stage's single card pack of the world's cards at the Trading Post (once).
  final bool cardPack;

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
      DailyTheme.sunken: [
        'The Soggy Sock Trench',
        'Puddle Reef of the 7:42',
        'The Drowned Laundromat',
        'Shipwreck of the Leaky Roof',
        'The Endless Shower Abyss',
      ],
      DailyTheme.bazaar: [
        'The Express Lane Dunes',
        'Oasis of the Free Samples',
        'The Wonky Trolley Caravan',
        'Market of Final Offers',
        'The Parcel Mirage',
      ],
      DailyTheme.swamp: [
        'The Leftover Bog',
        'Mire of the Endless Meeting',
        'The Sourdough Marshes',
        'Hump Day Hollow',
        'The Overflowing Bin Fen',
      ],
      DailyTheme.temple: [
        'The Junk Drawer Catacombs',
        'Shrine of the Lost Receipt',
        'The All-Nighter Archives',
        'Hall of Unread Emails',
        'The Ancient Remote Sanctum',
      ],
      DailyTheme.frontier: [
        'The Post Office Showdown',
        'Last Bus Gulch',
        'The Split Bill Saloon',
        'Vending Machine Canyon',
        'The Friday Clock-Out Trail',
      ],
      DailyTheme.sky: [
        'The Armrest Archipelago',
        'Security Line Summit',
        'The Window Seat Isles',
        'Lost Luggage Lagoon',
        'The Weekend Plan Heights',
      ],
      DailyTheme.candy: [
        'The Mixing Bowl Mountains',
        'Office Cake Plaza',
        'The Sugar Rush Rapids',
        'Midnight Snack Palace',
        'The Last Diet-Free Day',
      ],
    },
  );
}
