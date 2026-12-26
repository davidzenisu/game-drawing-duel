import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/upgrades.dart';

const _players = ['Alex', 'Sam', 'Robin', 'Kim', 'Jo'];

/// A challenger of [subject] drawn in [theme], with [boost] boost stars.
RankedChallenger _challenger(
  String id,
  DailyTheme theme, {
  String subject = 'Sam',
  int boost = 0,
}) => RankedChallenger(
  card: CharacterCard(
    id: id,
    subject: subject,
    title: 'Title $id',
    rarity: Rarity.hero,
    prompt: '',
    artist: 'Alex',
    sketch: Sketch.empty,
    theme: theme,
  ),
  stars: Stars.ofChallenger(boost),
  fights: 1,
  wins: 0,
);

OwnedCard _hero(String id, String subject, Rarity rarity) => OwnedCard(
  CharacterCard(
    id: id,
    subject: subject,
    title: 'Hero $id',
    rarity: rarity,
    prompt: '',
    artist: subject,
    sketch: Sketch.empty,
  ),
);

const _noRates = WeekWinRates(fromDay: 8, toDay: 14, rates: []);

void main() {
  test("crowd favourites get extra stars by their Arena rank in the world", () {
    expect(Campaign.arenaStars([for (var r = 12; r > 0; r--) r.toDouble()]), [
      2,
      1,
      1,
      1,
      ...List.filled(8, 0),
    ], reason: 'top 10% +2, top 30% +1');
    expect(Campaign.arenaStars([null, 3, 1, 5, null]), [
      0,
      0,
      0,
      1,
      0,
    ], reason: 'unrated ones get none');
    expect(Campaign.arenaStars(List.filled(5, 2.0)), [
      2,
      1,
      0,
      0,
      0,
    ], reason: 'ties in their order');
    expect(Campaign.arenaStars(const []), isEmpty);
  });

  test('stages fight 3 to 7 fights, more in each', () {
    expect(Campaign.fightCounts(7), [3, 4, 4, 5, 6, 6, 7]);
    expect(Campaign.fightCounts(1), [3]);
  });

  test("a stage's stars rise from 10 to 50 in all", () {
    expect([for (var i = 0; i < 7; i++) Campaign.stageStars(i, 7)], [10, 17, 23, 30, 37, 43, 50]);
    expect(Campaign.maxStars, 15, reason: 'four legends win a fight without win rates');
  });

  group('generating a world', () {
    // Forest is the hardest theme (boosted), beach the easiest; snow has a
    // single challenger, castle a single one that's crowned, the others
    // none.
    final challengers = [
      for (var i = 0; i < 6; i++)
        _challenger('forest$i', DailyTheme.forest, subject: _players[i % 5], boost: 4),
      for (var i = 0; i < 3; i++) _challenger('beach$i', DailyTheme.beach, subject: _players[i]),
      _challenger('snow0', DailyTheme.snow, boost: 1),
      _challenger('castle0', DailyTheme.castle, boost: 6),
    ];
    const ratings = {
      'forest0': 0.5,
      'forest1': 4.0,
      'forest2': 2.0,
      'forest3': 3.0,
      'forest4': 9.0,
      'beach2': 2.0,
    };
    CampaignWorld generate() => Campaign.generate(
      id: 'w',
      week: 7,
      number: 1,
      challengers: challengers,
      crowned: {'castle0'},
      ratings: ratings,
      winRates: _noRates,
      seed: 1,
    );
    final world = generate();
    int total(CampaignStage s) => s.fights.fold(0, (sum, f) => sum + f.stars);

    test('makes every theme a stage, the easiest first, without crowned challengers', () {
      expect({for (final s in world.stages) s.theme}, DailyTheme.seasons.first.toSet());
      expect(world.stages.first.theme, DailyTheme.beach);
      expect(world.stages.last.theme, DailyTheme.forest);
      expect(world.stages.map((s) => s.number), [1, 2, 3, 4, 5, 6, 7]);
      for (final stage in world.stages) {
        for (final fight in stage.fights) {
          expect(fight.foes.map((f) => f.card.id), isNot(contains('castle0')));
        }
      }
    });

    test("gives every stage its fights and stars, harder stage by stage", () {
      expect([for (final s in world.stages) s.fights.length], Campaign.fightCounts(7));
      for (final (i, stage) in world.stages.indexed) {
        // Short of it only when the weakest challenger (3 ★) would take it over 50.
        final enough =
            total(stage) >= Campaign.stageStars(i, 7) || total(stage) + 3 > Campaign.lastStageStars;
        expect(enough, isTrue, reason: '${stage.title}: ${total(stage)} ★');
        expect(total(stage), lessThanOrEqualTo(Campaign.lastStageStars));
        for (final fight in stage.fights) {
          expect(fight.foes.length, lessThanOrEqualTo(Campaign.maxChallengers));
          expect(fight.stars, lessThanOrEqualTo(Campaign.maxStars));
        }
      }
      expect(total(world.stages.last), greaterThan(total(world.stages.first)));
    });

    test("the last fight of a stage is the boss, its top-rated challenger's", () {
      for (final stage in world.stages) {
        final stars = [for (final f in stage.fights.take(stage.fights.length - 1)) f.stars];
        expect(stars, [...stars]..sort(), reason: '${stage.title}: weakest first');
        expect(stage.boss, same(stage.fights.last));
      }
      String bossOf(DailyTheme theme) =>
          world.stages.firstWhere((s) => s.theme == theme).boss.lead.card.id;
      expect(bossOf(DailyTheme.forest), 'forest4', reason: "the forest's top-rated");
      expect(
        bossOf(DailyTheme.beach),
        'beach2',
        reason: "the beach's top-rated, though it has no more stars",
      );
      final first = world.stages.first;
      expect(
        first.title,
        '${first.boss.lead.card.subject}, ${first.boss.lead.card.title} in ${first.name}',
      );
      expect(first.subtitle, 'Stage 1 · ${first.theme.label}');
      expect(world.title, world.name, reason: 'no Arena winner to present it');
      expect(world.subtitle, 'Week 1');
    });

    test(
      'a theme fights its own challengers first, then borrows, with as much variety as it can',
      () {
        final beach = world.stages.first;
        expect({for (final f in beach.fights) f.lead.card.id}, {'beach0', 'beach1', 'beach2'});
        final snow = world.stages.firstWhere((s) => s.theme == DailyTheme.snow);
        expect(snow.fights.map((f) => f.lead.card.id), contains('snow0'));
        for (final stage in world.stages) {
          final leads = [for (final f in stage.fights) f.lead.card.id];
          expect(
            leads.toSet(),
            hasLength(leads.length),
            reason: '${stage.title}: 10 challengers for at most 7 fights',
          );
        }
        final everyone = {
          for (final s in world.stages)
            for (final f in s.fights)
              for (final foe in f.foes) foe.card.id,
        };
        expect(everyone, hasLength(10), reason: 'every challenger but the crowned one');
      },
    );

    test("a theme's challengers not fought in its stage show in its gallery", () {
      for (final stage in world.stages) {
        final fought = {
          for (final f in stage.fights)
            for (final foe in f.foes) foe.card.id,
        };
        final own = [
          for (final c in challengers)
            if (c.card.scenery == stage.theme && c.card.id != 'castle0') c.card.id,
        ];
        expect(
          {for (final g in stage.gallery) g.card.id},
          {
            for (final id in own)
              if (!fought.contains(id)) id,
          },
          reason: stage.title,
        );
      }
    });

    test('gives crowd favourites their Arena stars', () {
      final favourite = world.stages
          .expand((s) => s.fights)
          .expand((f) => f.foes)
          .firstWhere((f) => f.card.id == 'forest4');
      expect(favourite.arenaStars, 2, reason: 'the best-rated of 6: the top 10%');
      expect(favourite.stars, Stars.ofChallenger(4) + 2);
    });

    test('picks only twists a stage can meet', () {
      for (final stage in world.stages) {
        expect(stage.twist.reachable(stage.fights, _noRates, ability: stage.ability), isTrue);
      }
    });

    test('makes only the themes it is given stages, when its week had fewer days of fights', () {
      final short = Campaign.generate(
        id: 'w',
        week: 7,
        number: 1,
        challengers: challengers,
        crowned: {'castle0'},
        ratings: ratings,
        winRates: _noRates,
        seed: 1,
        themes: [DailyTheme.castle, DailyTheme.snow],
      );
      expect(
        [for (final s in short.stages) s.theme],
        [DailyTheme.snow, DailyTheme.castle],
        reason: 'easiest first',
      );
      expect([for (final s in short.stages) s.number], [1, 2]);
      expect([for (final s in short.stages) s.fights.length], Campaign.fightCounts(2));
    });

    group('with win rates', () {
      // Sam beats everyone; Robin and Jo beat Kim.
      WinRate beats(String a, String b) => WinRate(
        player: Player(id: a.toLowerCase(), name: a),
        against: Player(id: b.toLowerCase(), name: b),
        matchups: 4,
        wins: 4,
        voters: 3,
      );
      final rates = WeekWinRates(
        fromDay: 8,
        toDay: 14,
        rates: [
          beats('Sam', 'Robin'),
          beats('Sam', 'Kim'),
          beats('Sam', 'Jo'),
          beats('Robin', 'Kim'),
          beats('Jo', 'Kim'),
        ],
      );
      CampaignWorld world(
        List<RankedChallenger> challengers,
        WeekWinRates winRates, {
        Map<String, double> ratings = const {},
      }) => Campaign.generate(
        id: 'w',
        week: 7,
        number: 1,
        challengers: challengers,
        crowned: const {},
        ratings: ratings,
        winRates: winRates,
        seed: 1,
        themes: [DailyTheme.castle, DailyTheme.forest],
      );

      test('a player\'s net win-rate stars against a full team', () {
        final net = Campaign.netWinRates(rates.rates);
        // Sam: +3 over 4 players, for each of 4 heroes.
        expect(net, {'Sam': 3.0, 'Robin': 0.0, 'Jo': 0.0, 'Kim': -3.0});
        final sam = CampaignFoe(
          entry: _challenger('s', DailyTheme.forest),
          rating: null,
          arenaStars: 0,
        );
        expect(Campaign.effectiveStars(sam, net), 6.0);
        expect(Campaign.netWinRates(const []), isEmpty);
      });

      test('order the fights: weakest first with win rates in, the top-rated boss last', () {
        final challengers = [
          _challenger('sam0', DailyTheme.castle),
          _challenger('kim0', DailyTheme.castle, subject: 'Kim'),
          _challenger('jo0', DailyTheme.castle, subject: 'Jo', boost: 1),
          _challenger('robin0', DailyTheme.forest, subject: 'Robin', boost: 1),
        ];
        const ratings = {'kim0': 2.0};
        final plain = world(challengers, _noRates, ratings: ratings);
        expect(plain.stages.first.theme, DailyTheme.castle);
        expect(
          [for (final f in plain.stages.first.fights.take(3)) f.lead.card.id],
          ['sam0', 'jo0', 'kim0'],
          reason: 'the fewest stars first',
        );
        final castle = world(
          challengers,
          rates,
          ratings: ratings,
        ).stages.firstWhere((s) => s.theme == DailyTheme.castle);
        expect(
          [for (final f in castle.fights.take(3)) f.lead.card.id],
          ['jo0', 'sam0', 'kim0'],
          reason:
              "Sam beats three players: Sam's challenger is harder than Jo's; Kim's is still the boss, as the top-rated",
        );
      });

      test('order the stages', () {
        final challengers = [
          _challenger('sam0', DailyTheme.castle),
          _challenger('robin0', DailyTheme.forest, subject: 'Robin', boost: 1),
        ];
        expect(
          [for (final s in world(challengers, _noRates).stages) s.theme],
          [DailyTheme.castle, DailyTheme.forest],
        );
        expect(
          [for (final s in world(challengers, rates).stages) s.theme],
          [DailyTheme.forest, DailyTheme.castle],
          reason:
              "Sam's theme is harder with Sam's win rates, though its challenger has fewer stars",
        );
      });
    });

    test('never has more than 3 drawings of a player in a stage', () {
      // Sam drew five of the forest's six, the best-rated ones; the forest
      // is the harder stage, with 7 fights.
      final short = Campaign.generate(
        id: 'w',
        week: 7,
        number: 1,
        challengers: [
          for (var i = 0; i < 5; i++) _challenger('sam$i', DailyTheme.forest, boost: 4),
          _challenger('kim0', DailyTheme.forest, subject: 'Kim'),
          _challenger('jo0', DailyTheme.beach, subject: 'Jo'),
        ],
        crowned: const {},
        ratings: {for (var i = 0; i < 5; i++) 'sam$i': 9.0 - i},
        winRates: _noRates,
        seed: 1,
        themes: [DailyTheme.forest, DailyTheme.beach],
      );
      final forest = short.stages.last;
      expect((forest.theme, forest.fights.length), (DailyTheme.forest, 7));
      final drawings = {
        for (final f in forest.fights)
          for (final foe in f.foes) foe.card.id,
      };
      expect(drawings.where((id) => id.startsWith('sam')).toSet(), {
        'sam0',
        'sam1',
        'sam2',
      }, reason: "Sam's best three");
      expect(drawings, contains('kim0'), reason: 'a lower-ranked drawing instead');
      expect([for (final g in forest.gallery) g.card.id], ['sam3', 'sam4']);
    });

    test('is the same every time it is generated', () {
      final again = generate();
      String fights(CampaignStage s) =>
          [for (final f in s.fights) f.foes.map((foe) => foe.card.id).join('+')].join(', ');
      expect(again.name, world.name);
      expect(
        [for (final s in again.stages) (s.name, s.twist, fights(s))],
        [for (final s in world.stages) (s.name, s.twist, fights(s))],
      );
      expect(world.subtitle, 'Week 1');
    });

    test('opens a stage once the one before is cleared', () {
      expect(world.isOpen(world.stages[0]), isTrue);
      expect(world.isOpen(world.stages[1]), isFalse);
      final cleared = world.withProgress({1: const StageProgress(cleared: true)});
      expect(cleared.isOpen(cleared.stages[1]), isTrue);
      expect(cleared.stagesCleared, 1);
    });

    test("every stage's boss has an ability it can still be beaten under", () {
      for (final stage in world.stages) {
        expect(
          stage.boss.stars,
          lessThanOrEqualTo(stage.ability!.maxBossStars),
          reason: stage.title,
        );
      }
    });

    test(
      'a challenger boosted past a fight\'s stars is still its theme\'s boss, its stars capped',
      () {
        // 3 + 13 boost stars and a crowd favourite: 18 stars of its own.
        final top = _challenger('top', DailyTheme.forest, subject: 'Kim', boost: 13);
        final capped = Campaign.generate(
          id: 'w',
          week: 7,
          number: 1,
          challengers: [
            top,
            for (var i = 0; i < 4; i++)
              _challenger('forest$i', DailyTheme.forest, subject: _players[i]),
          ],
          crowned: const {},
          ratings: {'top': 9.0, for (var i = 0; i < 4; i++) 'forest$i': 1.0 - i / 10},
          winRates: _noRates,
          seed: 1,
          themes: [DailyTheme.forest],
        );
        final boss = capped.stages.single.boss;
        expect(boss.lead.card.id, 'top');
        expect(boss.foes, hasLength(1));
        expect(boss.lead.stars, Campaign.maxStars);
        expect(
          boss.lead.starParts,
          const ChallengerStars(boost: Campaign.maxStars - Stars.challengerBase),
        );
        expect(capped.stages.single.ability!.maxBossStars, Campaign.maxStars);
      },
    );

    test('a challenger\'s Arena stars give way first past a fight\'s stars', () {
      final foe = CampaignFoe(
        entry: _challenger('c', DailyTheme.forest, boost: 11),
        rating: 9,
        arenaStars: 2,
      );
      expect(foe.starParts, const ChallengerStars(boost: 11, arena: 1));
      expect(foe.stars, Campaign.maxStars);
    });

    test('a world without challengers has no stages', () {
      final empty = Campaign.generate(
        id: 'e',
        week: 7,
        number: 1,
        challengers: const [],
        crowned: const {},
        ratings: const {},
        winRates: _noRates,
      );
      expect(empty.stages, isEmpty);
    });
  });

  test('twists count the boss ability', () {
    // A boss of Robin's with [stars] stars.
    CampaignFight boss(int stars, {String subject = 'Robin'}) => CampaignFight([
      CampaignFoe(
        entry: _challenger('b', DailyTheme.forest, subject: subject),
        rating: null,
        arenaStars: stars - Stars.ofChallenger(0),
      ),
    ]);
    final eight = [boss(8)];
    expect(
      CampaignTwist.noLegends.reachable(eight, _noRates),
      isTrue,
      reason: 'four heroes win 12 to 8',
    );
    expect(
      CampaignTwist.noLegends.reachable(eight, _noRates, ability: CampaignAbility.crowd),
      isFalse,
      reason: 'but not 12 to 12',
    );
    expect(
      CampaignTwist.noLegends.reachable(eight, _noRates, ability: CampaignAbility.shield),
      isTrue,
    );
    expect(
      CampaignTwist.noLegends.reachable([boss(9)], _noRates, ability: CampaignAbility.giantSlayer),
      isFalse,
    );
    expect(
      CampaignTwist.humbleBeginnings.reachable([boss(3)], _noRates, ability: CampaignAbility.mimic),
      isFalse,
    );
    expect(CampaignTwist.humbleBeginnings.reachable([boss(3)], _noRates), isTrue);
    expect(
      CampaignTwist.loneWolf.reachable([boss(2)], _noRates, ability: CampaignAbility.legendHunter),
      isTrue,
    );
    expect(
      CampaignTwist.loneWolf.reachable([boss(3)], _noRates, ability: CampaignAbility.legendHunter),
      isFalse,
    );
    expect(
      CampaignTwist.loneWolf.reachable(
        [boss(3), boss(3)],
        _noRates,
        ability: CampaignAbility.legendHunter,
      ),
      isTrue,
      reason: 'a legend wins the fight before the boss',
    );

    final rates = WeekWinRates(
      fromDay: 8,
      toDay: 14,
      rates: [
        for (final p in ['Sam', 'Kim'])
          WinRate(
            player: Player(id: p, name: p),
            against: const Player(id: 'Robin', name: 'Robin'),
            matchups: 4,
            wins: 4,
            voters: 3,
          ),
      ],
    );
    expect(CampaignTwist.winRateWizard.reachable(eight, rates), isTrue);
    expect(
      CampaignTwist.winRateWizard.reachable(eight, rates, ability: CampaignAbility.shield),
      isFalse,
    );
    expect(
      CampaignTwist.winRateWizard.reachable(
        [boss(3), boss(8)],
        rates,
        ability: CampaignAbility.shield,
      ),
      isTrue,
    );
    final withSam = CampaignFight([...boss(8).foes, ...boss(1, subject: 'Sam').foes]);
    expect(
      CampaignTwist.winRateWizard.reachable([withSam], rates),
      isFalse,
      reason: "the challengers' players can't fight",
    );
    expect(CampaignTwist.noLegends.reachable([boss(12)], rates), isTrue, reason: 'win rates help');
  });

  group('fights and medals', () {
    final foe = CampaignFoe(
      entry: _challenger('c', DailyTheme.forest, boost: 1),
      rating: null,
      arenaStars: 0,
    );
    final single = CampaignFight([foe]);
    final stage = CampaignStage(
      number: 1,
      theme: DailyTheme.forest,
      name: 'Test',
      fights: [single, single],
      gallery: const [],
      twist: CampaignTwist.loneWolf,
      heroPar: 4,
    );
    // Sam's portraits clearly beat Robin's in the Arena.
    final rates = WeekWinRates(
      fromDay: 8,
      toDay: 14,
      rates: [
        WinRate(
          player: const Player(id: 'sam', name: 'Sam'),
          against: const Player(id: 'robin', name: 'Robin'),
          matchups: 4,
          wins: 4,
          voters: 3,
        ),
      ],
    );
    final world = CampaignWorld(
      id: 'w',
      week: 7,
      number: 1,
      name: 'W',
      stages: [stage],
      winRates: rates,
    );
    FightSetup fight(List<OwnedCard> fighters) => Campaign.fight(
      id: 'f',
      owner: const Player(id: 'you', name: 'Pat', isYou: true),
      day: 8,
      world: world,
      fight: single,
      fighters: fighters,
    );

    test('one hero per player in a team, each hero once per stage', () {
      final legend = _hero('l', 'Alex', Rarity.legend);
      final basic = _hero('b', 'Alex', Rarity.basic);
      expect(
        Campaign.problem(stage, StageProgress.none, [legend, basic]),
        'Pick fighters of different players.',
      );
      expect(Campaign.problem(stage, StageProgress.none, [legend]), isNull);
      expect(
        Campaign.problem(stage, StageProgress.none, [_hero('s', 'Sam', Rarity.legend)]),
        "Pick fighters of other players than the challengers'.",
      );
      // 4 + 1 ★ against 3 + 1.
      final first = fight([legend, _hero('k', 'Kim', Rarity.basic)]);
      expect(first.fightersWin, isTrue);
      final progress = StageProgress(attempt: [first]);
      expect(Campaign.problem(stage, progress, [legend]), 'Each hero fights once per stage.');
      expect(Campaign.problem(stage, progress, [_hero('x', 'Kim', Rarity.basic)]), isNull);
      // A tie goes to the challenger and ends the attempt.
      final lost = StageProgress(
        attempt: [
          fight([legend]),
        ],
      );
      expect(lost.failed, isTrue);
      expect(
        Campaign.problem(stage, lost, [_hero('x', 'Kim', Rarity.basic)]),
        'This attempt is over: try the stage again.',
      );
    });

    test('the challenger takes its win-rate stars against heroes it beat, and its Arena stars', () {
      final favourite = CampaignFoe(
        entry: _challenger('fav', DailyTheme.forest, subject: 'Sam'),
        rating: 9,
        arenaStars: 2,
      );
      final f = Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 8,
        world: world,
        fight: CampaignFight([favourite]),
        fighters: [_hero('r', 'Robin', Rarity.legend)],
      );
      expect(f.challengerExtraStars, 1);
      expect(f.arenaStars, 2);
      expect(f.challengerTotal, 3 + 1 + 2);
      expect(f.fightersWin, isFalse);
    });

    test('four legends beat a challenger boosted past a fight\'s stars', () {
      final f = Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 8,
        world: world,
        fight: CampaignFight([
          CampaignFoe(
            entry: _challenger('top', DailyTheme.forest, subject: 'Kim', boost: 13),
            rating: 9,
            arenaStars: 2,
          ),
        ]),
        fighters: [
          for (final p in ['Alex', 'Jo', 'Robin', 'Sam']) _hero(p, p, Rarity.legend),
        ],
      );
      expect((f.boostStars, f.arenaStars), (Campaign.maxStars - Stars.challengerBase, 0));
      expect(f.challengerTotal, Campaign.maxStars);
      expect(f.fightersWin, isTrue);
    });

    test('a fight with more challengers: their stars add up, each meets every hero', () {
      final sam = CampaignFoe(
        entry: _challenger('s', DailyTheme.forest, subject: 'Sam', boost: 1),
        rating: 7 / 3,
        arenaStars: 1,
      );
      final kim = CampaignFoe(
        entry: _challenger('k', DailyTheme.forest, subject: 'Kim'),
        rating: null,
        arenaStars: 0,
      );
      final pair = CampaignFight([sam, kim, sam]);
      expect(pair.stars, 5 + 3 + 5);
      expect(pair.names, 'Sam, Kim & Sam');
      final f = Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 15,
        world: world,
        fight: pair,
        fighters: [
          for (final p in ['Robin', 'Alex', 'Jo']) _hero(p, p, Rarity.legend),
        ],
      );
      expect(f.challenger.id, 's');
      expect([for (final c in f.companions) c.id], ['k', 's']);
      expect(f.companionStars, 8);
      // Both Sams beat Robin's portraits in the Arena.
      expect(f.challengerExtraStars, 2);
      expect(f.challengerTotal, 13 + 2);
      expect(f.fighterTotal, 12);
      expect(f.fightersWin, isFalse);
    });

    test("a boss's ability changes its fight", () {
      final legend = _hero('l', 'Alex', Rarity.legend);
      final adventurer = _hero('a', 'Kim', Rarity.adventurer);
      final basic = _hero('b', 'Jo', Rarity.basic);
      final robin = _hero('r', 'Robin', Rarity.legend);
      FightSetup against(CampaignAbility ability, List<OwnedCard> team) => Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 8,
        world: world,
        fight: single,
        fighters: team,
        ability: ability,
      );
      // The challenger has 3 + 1 ★ and portrays Sam, whose portraits beat
      // Robin's.
      final slain = against(CampaignAbility.giantSlayer, [adventurer, legend, robin]);
      expect(slain.fighterAbilityStars, -4, reason: 'the first legend is ignored');
      expect(slain.fighterTotal, 2 + 4);
      expect(slain.challengerExtraStars, 1, reason: "Robin's legend still meets Sam");
      expect(against(CampaignAbility.mimic, [legend, adventurer, basic]).bossAbilityStars, 1);
      expect(against(CampaignAbility.crowd, [legend, adventurer, basic]).bossAbilityStars, 3);
      expect(against(CampaignAbility.legendHunter, [legend, robin, basic]).bossAbilityStars, 4);
      final rival = against(CampaignAbility.rival, [robin, basic]);
      expect(
        (rival.challengerExtraStars, rival.bossAbilityStars),
        (1, 1),
        reason: 'its win-rate stars twice',
      );
      expect(against(CampaignAbility.rival, [basic]).bossAbilityStars, 0);
      expect(CampaignAbility.rival.heroStars(robin.card, theirs: 1), -1);
      final shielded = against(CampaignAbility.shield, [robin]);
      expect((shielded.fighterExtraStars, shielded.challengerExtraStars), (0, 1));
      expect(against(CampaignAbility.crowd, [legend, adventurer, basic]).challengerTotal, 4 + 3);
      // Only the boss fight has it.
      expect(fight([legend, adventurer, basic]).bossAbilityStars, 0);
    });

    test('Thrifty counts the boss ability in its par', () {
      expect(Campaign.thriftyPar([single, single]), 2 + 2 + 1);
      expect(Campaign.thriftyPar([single, single], CampaignAbility.giantSlayer), 2 + 3 + 1);
    });

    test('Photo Finish takes every fight won by exactly 1 ★; Thrifty counts heroes', () {
      // 2 + 3 ★ against 3 + 1.
      final exact = fight([_hero('a', 'Alex', Rarity.adventurer), _hero('k', 'Kim', Rarity.hero)]);
      expect(exact.fighterTotal, 5);
      expect(exact.challengerTotal, 4);
      final big = fight([_hero('l', 'Alex', Rarity.legend), _hero('j', 'Jo', Rarity.hero)]);
      expect(Campaign.medals(stage, [exact, exact]), {
        CampaignMedal.photoFinish,
        CampaignMedal.thrifty,
      });
      expect(Campaign.medals(stage, [exact, big]), {CampaignMedal.thrifty});
      final three = fight([
        _hero('1', 'Alex', Rarity.adventurer),
        _hero('2', 'Kim', Rarity.adventurer),
        _hero('3', 'Jo', Rarity.basic),
      ]);
      expect(
        Campaign.medals(stage, [exact, three]),
        isNot(contains(CampaignMedal.thrifty)),
        reason: '5 heroes, par 4',
      );
    });

    test('the twists', () {
      final lone = fight([_hero('l', 'Alex', Rarity.legend)]);
      final pair = fight([_hero('l', 'Alex', Rarity.legend), _hero('s', 'Kim', Rarity.basic)]);
      final rest = fight([_hero('h', 'Jo', Rarity.hero), _hero('a', 'Robin', Rarity.adventurer)]);
      final basics = fight([
        for (final p in ['Alex', 'Kim', 'Jo', 'Robin']) _hero(p, p, Rarity.basic),
      ]);
      expect(CampaignTwist.loneWolf.met([pair, lone]), isTrue);
      expect(CampaignTwist.loneWolf.met([pair]), isFalse);
      expect(
        CampaignTwist.rainbow.met([pair, rest]),
        isTrue,
        reason: 'all four rarities over the stage',
      );
      expect(CampaignTwist.rainbow.met([pair]), isFalse);
      expect(CampaignTwist.rainbow.reachable([single], _noRates), isTrue);
      expect(CampaignTwist.humbleBeginnings.met([lone, basics]), isTrue);

      expect(CampaignTwist.noLegends.met([basics]), isTrue);
      expect(CampaignTwist.noLegends.met([basics, lone]), isFalse);
      expect(CampaignTwist.winRateWizard.met([basics]), isFalse);
    });
  });
}
