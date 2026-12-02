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

  group('generating a world', () {
    // Forest is the hardest theme (boosted), beach the easiest; castle has
    // a single challenger, crowned, so it's left out.
    final challengers = [
      for (var i = 0; i < 6; i++) _challenger('forest$i', DailyTheme.forest, subject: _players[i % 5], boost: 4),
      for (var i = 0; i < 3; i++) _challenger('beach$i', DailyTheme.beach, subject: _players[i]),
      _challenger('snow0', DailyTheme.snow, boost: 1),
      _challenger('castle0', DailyTheme.castle, boost: 6),
    ];
    final world = Campaign.generate(
      id: 'w',
      week: 7,
      number: 1,
      challengers: challengers,
      crowned: {'castle0'},
      ratings: {'forest0': 0.5, 'forest1': 4, 'forest2': 2, 'forest3': 3, 'forest4': 9, 'beach2': 2},
      winRates: _noRates,
      seed: 1,
    );

    test('leaves out crowned challengers and themes without any left', () {
      expect(world.stages.map((s) => s.theme), isNot(contains(DailyTheme.castle)));
      expect(world.stages, hasLength(3));
    });

    test('orders the stages from the easiest theme to the hardest', () {
      expect(world.stages.map((s) => s.theme), [DailyTheme.beach, DailyTheme.snow, DailyTheme.forest]);
      expect(world.stages.map((s) => s.number), [1, 2, 3]);
    });

    test('fights the best rated, weakest first, the boss last, and shows the rest', () {
      final forest = world.stages.last;
      expect(forest.fights, hasLength(5), reason: 'the hardest stage');
      // Unranked forest5 sits in the middle (rating 1), above forest0.
      expect(forest.fights.map((f) => f.card.id), ['forest5', 'forest2', 'forest3', 'forest1', 'forest4']);
      expect(forest.boss.card.id, 'forest4');
      expect(forest.gallery.map((c) => c.card.id), ['forest0']);
      expect(forest.bossLine, 'Boss: Jo, Title forest4');
      expect(forest.title, startsWith('3 · Enchanted Forest: '));
      // A theme with fewer challengers fights what it has.
      expect(world.stages[1].fights, hasLength(1));
    });

    test('gives crowd favourites their Arena stars', () {
      final boss = world.stages.last.boss;
      expect(boss.arenaStars, 2, reason: 'beats an average drawing 90%');
      expect(boss.stars, Stars.ofChallenger(4) + 2);
    });

    test('is the same every time it is generated', () {
      final again = Campaign.generate(
        id: 'w',
        week: 7,
        number: 1,
        challengers: challengers,
        crowned: {'castle0'},
        ratings: {'forest0': 0.5, 'forest1': 4, 'forest2': 2, 'forest3': 3, 'forest4': 9, 'beach2': 2},
        winRates: _noRates,
        seed: 1,
      );
      expect(again.name, world.name);
      expect([for (final s in again.stages) (s.name, s.twist)], [for (final s in world.stages) (s.name, s.twist)]);
      expect(world.title, startsWith('Week 1 · '));
    });

    test('opens a stage once the one before is cleared', () {
      expect(world.isOpen(world.stages[0]), isTrue);
      expect(world.isOpen(world.stages[1]), isFalse);
      final cleared = world.withProgress({1: const StageProgress(cleared: true)});
      expect(cleared.isOpen(cleared.stages[1]), isTrue);
      expect(cleared.stagesCleared, 1);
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
