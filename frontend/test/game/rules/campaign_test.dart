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

  test('stages fight 2 to 5 challengers, more in each', () {
    expect(Campaign.fightCounts(7), [2, 3, 3, 4, 4, 5, 5]);
    expect(Campaign.fightCounts(4), [2, 3, 4, 5]);
    expect(Campaign.fightCounts(1), [2]);
  });

  test('fight targets rise from 10 ★ to 15 ★, fight by fight and stage by stage', () {
    expect(Campaign.targetStars(0, 7, 0, 2), 10, reason: "the easiest stage's first fight");
    expect(Campaign.targetStars(0, 7, 1, 2), 12, reason: "the easiest stage's boss");
    expect(Campaign.targetStars(6, 7, 0, 5), 12, reason: "the hardest stage's first fight");
    expect(Campaign.targetStars(6, 7, 4, 5), 15, reason: "the hardest stage's boss");
    expect(Campaign.maxStars, 15, reason: 'four legends win it without win rates');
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

    test('makes every theme a stage, the easiest first, without crowned challengers', () {
      expect({for (final s in world.stages) s.theme}, DailyTheme.values.toSet());
      expect(world.stages.first.theme, DailyTheme.beach);
      expect(world.stages.last.theme, DailyTheme.forest);
      expect(world.stages.map((s) => s.number), [1, 2, 3, 4, 5, 6, 7]);
      for (final stage in world.stages) {
        expect(stage.fights.map((f) => f.card.id), isNot(contains('castle0')));
      }
    });

    test('fills every stage with its fights, borrowing from other themes', () {
      expect([for (final s in world.stages) s.fights.length], Campaign.fightCounts(7));
      final snow = world.stages.firstWhere((s) => s.theme == DailyTheme.snow);
      expect(snow.fights.map((f) => f.card.id), contains('snow0'));
      expect(snow.fights.where((f) => f.card.scenery != DailyTheme.snow), isNotEmpty, reason: 'borrowed');
      final castle = world.stages.firstWhere((s) => s.theme == DailyTheme.castle);
      expect(castle.fights, isNotEmpty, reason: 'its only challenger is crowned: all borrowed');
      expect(castle.gallery, isEmpty);
    });

    test('adds copies of a challenger up to its target, the boss last and hardest', () {
      final beach = world.stages.first;
      // Three stars a copy: four copies for 10 ★ or more.
      expect(beach.fights.first.copies, 4);
      expect(beach.fights.first.stars, 12);
      for (final stage in world.stages) {
        final hardest = stage.fights.map((f) => f.stars).reduce((a, b) => a > b ? a : b);
        expect(stage.boss.stars, hardest, reason: '${stage.title}: the last fight is the hardest');
        for (final f in stage.fights) {
          // One copy that's too much twice is all it can be.
          final single = f.copies == 1 && f.perCopy * 2 > Campaign.maxStars;
          expect(f.stars >= Campaign.firstStars || single, isTrue, reason: '${f.card.id} in ${stage.title}');
          expect(f.stars <= Campaign.maxStars || single, isTrue, reason: '${f.card.id} in ${stage.title}');
        }
      }
    });

    test('fights the best rated of a theme and shows the rest', () {
      final forest = world.stages.last;
      expect(forest.fights.map((f) => f.card.id), isNot(contains('forest0')), reason: 'the lowest rated');
      expect(forest.gallery.map((c) => c.card.id), ['forest0']);
      expect(forest.title, startsWith('7 · Enchanted Forest: '));
      expect(forest.bossLine, startsWith('Boss: '));
    });

    test('gives crowd favourites their Arena stars on every copy', () {
      final favourite = world.stages.expand((s) => s.fights).firstWhere((f) => f.card.id == 'forest4');
      expect(favourite.arenaStars, 2, reason: 'beats an average drawing 90%');
      expect(favourite.perCopy, Stars.ofChallenger(4) + 2);
      expect(favourite.stars, favourite.perCopy * favourite.copies);
    });

    test('picks only twists a stage can meet', () {
      for (final stage in world.stages) {
        expect(stage.twist.reachable(stage.fights, _noRates), isTrue);
        expect(stage.twist, isNot(CampaignTwist.loneWolf), reason: 'no legend alone beats 10 ★');
      }
    });

    test('is the same every time it is generated', () {
      final again = generate();
      expect(again.name, world.name);
      expect(
        [
          for (final s in again.stages)
            (s.name, s.twist, [for (final f in s.fights) '${f.card.id}×${f.copies}'].join(', ')),
        ],
        [
          for (final s in world.stages)
            (s.name, s.twist, [for (final f in s.fights) '${f.card.id}×${f.copies}'].join(', ')),
        ],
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
    final stage = CampaignStage(
      number: 1,
      theme: DailyTheme.forest,
      name: 'Test',
      fights: [foe, foe],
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
      foe: foe,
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
        foe: favourite,
        fighters: [_hero('r', 'Robin', Rarity.legend)],
      );
      expect(f.challengerExtraStars, 1);
      expect(f.arenaStars, 2);
      expect(f.challengerTotal, 3 + 1 + 2);
      expect(f.fightersWin, isFalse);
    });

    test('copies of a challenger each bring their stars, win rates count once', () {
      final trio = CampaignFoe(
        entry: _challenger('trio', DailyTheme.forest, subject: 'Sam', boost: 1),
        rating: 7 / 3,
        arenaStars: 1,
        copies: 3,
      );
      expect(trio.perCopy, 5);
      expect(trio.stars, 15);
      final f = Campaign.fight(
        id: 'f',
        owner: const Player(id: 'you', name: 'Pat', isYou: true),
        day: 15,
        world: world,
        foe: trio,
        fighters: [
          for (final p in ['Robin', 'Alex', 'Kim', 'Jo']) _hero(p, p, Rarity.legend),
        ],
      );
      expect(f.challengerCopies, 3);
      expect(f.challengerTotal, 15 + 1, reason: "once for Robin's legend, whom Sam's portraits beat");
      expect(f.fighterTotal, 16);
      expect(f.fightersWin, isFalse, reason: 'ties go to the challenger');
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
