import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/upgrades.dart';

const _players = ['Alex', 'Sam', 'Robin', 'Kim', 'Jo'];

/// A challenger of [subject] drawn in [theme], with [boost] boost stars.
RankedChallenger _challenger(String id, DailyTheme theme, {String subject = 'Sam', int boost = 0}) => RankedChallenger(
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
  test('crowd favourites get extra stars from their Arena rating', () {
    expect(Campaign.arenaStars(null), 0, reason: 'unranked');
    expect(Campaign.arenaStars(1), 0, reason: 'beats an average drawing 50%');
    expect(Campaign.arenaStars(7 / 3), 1, reason: '70%');
    expect(Campaign.arenaStars(4), 1, reason: '80%');
    expect(Campaign.arenaStars(17 / 3), 2, reason: '85%');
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
      for (var i = 0; i < 6; i++) _challenger('forest$i', DailyTheme.forest, subject: _players[i % 5], boost: 4),
      for (var i = 0; i < 3; i++) _challenger('beach$i', DailyTheme.beach, subject: _players[i]),
      _challenger('snow0', DailyTheme.snow, boost: 1),
      _challenger('castle0', DailyTheme.castle, boost: 6),
    ];
    const ratings = {'forest0': 0.5, 'forest1': 4.0, 'forest2': 2.0, 'forest3': 3.0, 'forest4': 9.0, 'beach2': 2.0};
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
      expect({for (final s in world.stages) s.theme}, DailyTheme.values.toSet());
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
        final enough = total(stage) >= Campaign.stageStars(i, 7) || total(stage) + 3 > Campaign.lastStageStars;
        expect(enough, isTrue, reason: '${stage.title}: ${total(stage)} ★');
        expect(total(stage), lessThanOrEqualTo(Campaign.lastStageStars));
        for (final fight in stage.fights) {
          expect(fight.foes.length, lessThanOrEqualTo(Campaign.maxChallengers));
          expect(fight.stars, lessThanOrEqualTo(Campaign.maxStars));
        }
      }
      expect(total(world.stages.last), greaterThan(total(world.stages.first)));
    });

    test('the last fight of a stage is the hardest, the boss', () {
      for (final stage in world.stages) {
        final stars = [for (final f in stage.fights) f.stars];
        expect(stars, [...stars]..sort(), reason: '${stage.title}: weakest first');
        expect(stage.boss, same(stage.fights.last));
      }
      expect(world.stages.first.bossLine, startsWith('Boss: '));
    });

    test('a theme fights its own challengers first, then borrows, with as much variety as it can', () {
      final beach = world.stages.first;
      expect({for (final f in beach.fights) f.lead.card.id}, {'beach0', 'beach1', 'beach2'});
      final snow = world.stages.firstWhere((s) => s.theme == DailyTheme.snow);
      expect(snow.fights.map((f) => f.lead.card.id), contains('snow0'));
      for (final stage in world.stages) {
        final leads = [for (final f in stage.fights) f.lead.card.id];
        expect(leads.toSet(), hasLength(leads.length), reason: '${stage.title}: 10 challengers for at most 7 fights');
      }
      final everyone = {
        for (final s in world.stages)
          for (final f in s.fights)
            for (final foe in f.foes) foe.card.id,
      };
      expect(everyone, hasLength(10), reason: 'every challenger but the crowned one');
    });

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
      expect(favourite.arenaStars, 2, reason: 'beats an average drawing 90%');
      expect(favourite.stars, Stars.ofChallenger(4) + 2);
    });

    test('picks only twists a stage can meet', () {
      for (final stage in world.stages) {
        expect(stage.twist.reachable(stage.fights, _noRates), isTrue);
      }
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
      expect(world.title, startsWith('Week 1 · '));
    });

    test('opens a stage once the one before is cleared', () {
      expect(world.isOpen(world.stages[0]), isTrue);
      expect(world.isOpen(world.stages[1]), isFalse);
      final cleared = world.withProgress({1: const StageProgress(cleared: true)});
      expect(cleared.isOpen(cleared.stages[1]), isTrue);
      expect(cleared.stagesCleared, 1);
    });

    test('every stage has a rule card its fights can be won under', () {
      for (final stage in world.stages) {
        final rule = stage.rule!;
        for (final f in stage.fights) {
          expect(f.stars, lessThan(rule.maxTeamStars), reason: '${stage.title}: ${rule.label}');
        }
      }
    });

    test('before every fight but the boss, a risky way: one more challenger, for a reward', () {
      for (final stage in world.stages) {
        expect(stage.riskyAt(stage.fights.length - 1), isNull, reason: 'the boss has one way');
        for (final (i, steady) in stage.fights.indexed) {
          final risky = stage.riskyAt(i);
          if (risky == null) continue;
          expect(risky.foes.take(steady.foes.length).map((f) => f.card.id), steady.foes.map((f) => f.card.id));
          expect(risky.foes, hasLength(steady.foes.length + 1));
          expect(risky.reward, isNotNull);
          expect(risky.stars, lessThanOrEqualTo(Campaign.maxStars));
          expect(risky.stars, lessThan(stage.rule!.maxTeamStars));
          expect(stage.fightAt(i, risky: true), same(risky));
          expect(stage.fightAt(i), same(steady));
        }
      }
      expect(world.stages.expand((s) => s.risky).whereType<CampaignFight>(), isNotEmpty);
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

  group('fights and medals', () {
    final foe = CampaignFoe(entry: _challenger('c', DailyTheme.forest, boost: 1), rating: null, arenaStars: 0);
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
    final world = CampaignWorld(id: 'w', week: 7, number: 1, name: 'W', stages: [stage], winRates: rates);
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
      expect(Campaign.problem(stage, StageProgress.none, [legend, basic]), 'Pick fighters of different players.');
      expect(Campaign.problem(stage, StageProgress.none, [legend]), isNull);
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

    test('a fight with more challengers: their stars add up, each meets every hero', () {
      final sam = CampaignFoe(
        entry: _challenger('s', DailyTheme.forest, subject: 'Sam', boost: 1),
        rating: 7 / 3,
        arenaStars: 1,
      );
      final kim = CampaignFoe(entry: _challenger('k', DailyTheme.forest, subject: 'Kim'), rating: null, arenaStars: 0);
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
      expect(
        CampaignTwist.mirrorMatch.met([
          Campaign.fight(
            id: 'm',
            owner: const Player(id: 'you', name: 'Pat', isYou: true),
            day: 15,
            world: world,
            fight: pair,
            fighters: [_hero('kim', 'Kim', Rarity.legend)],
          ),
        ]),
        isTrue,
        reason: 'Kim against a companion portraying Kim',
      );
    });

    test('rule cards change how heroes count', () {
      final legend = _hero('l', 'Alex', Rarity.legend);
      final basic = _hero('b', 'Kim', Rarity.basic);
      final samHero = _hero('s', 'Sam', Rarity.hero);
      FightSetup under(CampaignRule rule, List<OwnedCard> team) => Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 8,
        world: world,
        fight: single,
        fighters: team,
        rule: rule,
      );
      expect(under(CampaignRule.basicsDouble, [legend, basic]).fighterTotal, 4 + 2);
      expect(under(CampaignRule.tiredLegends, [legend, basic]).fighterTotal, 2 + 1);
      // The challenger portrays Sam.
      expect(under(CampaignRule.homeCrowd, [samHero, basic]).fighterTotal, 3 + 2 + 1);
      expect(under(CampaignRule.mixedParty, [legend, basic]).fighterTotal, 5);
      // Sam's portraits beat Robin's: upside down, Robin's heroes get the star.
      final robin = _hero('r', 'Robin', Rarity.legend);
      final normal = fight([robin]);
      expect((normal.fighterExtraStars, normal.challengerExtraStars), (0, 1));
      final flipped = under(CampaignRule.upsideDown, [robin]);
      expect((flipped.fighterExtraStars, flipped.challengerExtraStars), (1, 0));
    });

    test('narrow pass and mixed party limit the team', () {
      CampaignStage withRule(CampaignRule rule) => CampaignStage(
        number: 1,
        theme: DailyTheme.forest,
        name: 'Test',
        fights: [single, single],
        gallery: const [],
        twist: CampaignTwist.loneWolf,
        heroPar: 4,
        rule: rule,
      );
      final four = [
        for (final p in ['Alex', 'Kim', 'Jo', 'Robin']) _hero(p, p, Rarity.legend),
      ];
      expect(
        Campaign.problem(withRule(CampaignRule.narrowPass), StageProgress.none, four),
        'Narrow pass: at most 3 heroes a fight.',
      );
      expect(Campaign.problem(withRule(CampaignRule.narrowPass), StageProgress.none, four.take(3).toList()), isNull);
      expect(
        Campaign.problem(withRule(CampaignRule.mixedParty), StageProgress.none, four.take(2).toList()),
        'Mixed party: no two heroes of the same rarity.',
      );
      expect(
        Campaign.problem(withRule(CampaignRule.mixedParty), StageProgress.none, [
          _hero('a', 'Alex', Rarity.legend),
          _hero('k', 'Kim', Rarity.basic),
        ]),
        isNull,
      );
    });

    test('rewards: a won rally adds stars to the boss fight, a second wind frees its heroes', () {
      final legend = _hero('l', 'Alex', Rarity.legend);
      final kim = _hero('k', 'Kim', Rarity.basic);
      final won = fight([legend, kim]);
      final lost = fight([kim]);
      final rallied = StageProgress(attempt: [won], rewards: const [CampaignReward.rally]);
      expect(rallied.rallyStars, CampaignReward.rallyStars);
      expect(rallied.used, {'l', 'k'});
      final rested = StageProgress(attempt: [won], rewards: const [CampaignReward.secondWind]);
      expect(rested.used, isEmpty, reason: 'they can fight again');
      expect(rested.rallyStars, 0);
      expect(
        StageProgress(attempt: [lost], rewards: const [CampaignReward.rally]).rallyStars,
        0,
        reason: 'lost',
      );
      final boss = Campaign.fight(
        id: 'b',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 8,
        world: world,
        fight: single,
        fighters: [kim],
        rallyStars: 2,
      );
      expect(boss.fighterTotal, 1 + 2);
    });

    test('Photo Finish takes every fight won by exactly 1 ★; Thrifty counts heroes', () {
      // 2 + 3 ★ against 3 + 1.
      final exact = fight([_hero('a', 'Alex', Rarity.adventurer), _hero('k', 'Kim', Rarity.hero)]);
      expect(exact.fighterTotal, 5);
      expect(exact.challengerTotal, 4);
      final big = fight([_hero('l', 'Alex', Rarity.legend), _hero('j', 'Jo', Rarity.hero)]);
      expect(Campaign.medals(stage, [exact, exact]), {CampaignMedal.photoFinish, CampaignMedal.thrifty});
      expect(Campaign.medals(stage, [exact, big]), {CampaignMedal.thrifty});
      final three = fight([
        _hero('1', 'Alex', Rarity.adventurer),
        _hero('2', 'Kim', Rarity.adventurer),
        _hero('3', 'Jo', Rarity.basic),
      ]);
      expect(Campaign.medals(stage, [exact, three]), isNot(contains(CampaignMedal.thrifty)), reason: '5 heroes, par 4');
    });

    test('the twists', () {
      final lone = fight([_hero('l', 'Alex', Rarity.legend)]);
      final pair = fight([_hero('l', 'Alex', Rarity.legend), _hero('s', 'Sam', Rarity.basic)]);
      final basics = fight([
        for (final p in ['Alex', 'Kim', 'Jo', 'Robin']) _hero(p, p, Rarity.basic),
      ]);
      expect(CampaignTwist.loneWolf.met([pair, lone]), isTrue);
      expect(CampaignTwist.loneWolf.met([pair]), isFalse);
      expect(CampaignTwist.mirrorMatch.met([pair]), isTrue, reason: 'Sam against Sam');
      expect(CampaignTwist.mirrorMatch.met([lone]), isFalse);
      expect(CampaignTwist.humbleBeginnings.met([lone, basics]), isTrue);
      expect(CampaignTwist.noLegends.met([basics]), isTrue);
      expect(CampaignTwist.noLegends.met([basics, lone]), isFalse);
      expect(CampaignTwist.winRateWizard.met([basics]), isFalse);
    });
  });
}
