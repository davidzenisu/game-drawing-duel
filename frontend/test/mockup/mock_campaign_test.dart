import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A mockup game with extra heroes of every player: four legends and two
/// of every other rarity, enough to win any campaign fight under any rule.
class RichGame extends MockGameSession {
  RichGame() : super(seed: 1, launchDate: firstMonday);

  late final List<OwnedCard> _extra = [
    for (final rarity in Rarity.values.reversed)
      for (final player in server.players)
        for (var i = 0; i < (rarity == Rarity.legend ? 4 : 2); i++)
          OwnedCard(
            CharacterCard(
              id: '${rarity.name}-${player.name}-$i',
              subject: player.name,
              title: '${rarity.label} ${player.name} $i',
              rarity: rarity,
              prompt: '',
              artist: player.name,
              sketch: doodle,
            ),
          ),
  ];

  @override
  List<OwnedCard> get collection => [...super.collection, ..._extra];

  /// A team of the extra heroes that wins the next fight of [stage] in
  /// [world] (the [risky] way or not) under its rule, none of them used in
  /// this attempt: the strongest ones it may take, one at a time, until it
  /// wins. Empty if none does.
  List<OwnedCard> team(CampaignWorld world, CampaignStage stage, {bool risky = false}) {
    final progress = world.progressOf(stage);
    final index = progress.attempt.length;
    final fight = stage.fightAt(index, risky: risky);
    final rule = stage.rule;
    final subjects = [for (final f in fight.foes) f.card.subject];
    final most = rule == CampaignRule.narrowPass ? CampaignRule.narrowPassFighters : 4;
    // What a hero brings, its win-rate stars and the challengers' against
    // it counted in.
    final rates = world.winRates;
    int worth(OwnedCard o) {
      final mine = o.card.subject;
      final net = subjects.fold(0, (sum, s) => sum + rates.extraStars(mine, s) - rates.extraStars(s, mine));
      return o.card.rarity.stars +
          (rule == CampaignRule.upsideDown ? -net : net) +
          (rule?.heroStars(o.card, subjects) ?? 0);
    }

    final candidates = [
      for (final o in _extra)
        if (!progress.used.contains(o.card.id)) o,
    ]..sort((a, b) => worth(b).compareTo(worth(a)));
    final picked = <OwnedCard>[];
    for (final o in candidates) {
      if (picked.length >= most) break;
      if (picked.any((p) => p.card.subject == o.card.subject)) continue;
      if (rule == CampaignRule.mixedParty && picked.any((p) => p.card.rarity == o.card.rarity)) continue;
      picked.add(o);
      final preview = Campaign.fight(
        id: 'p',
        owner: you,
        day: day,
        world: world,
        fight: fight,
        fighters: picked,
        rule: rule,
        rallyStars: index == stage.fights.length - 1 ? progress.rallyStars : 0,
      );
      if (preview.fightersWin) return picked;
    }
    return const [];
  }
}

void main() {
  test('a world opens once the Arena of its week is decided, without its crowned challengers', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 8, drawing: true);
    expect(game.hasCampaign, isTrue);
    expect(await game.campaignWorlds(), isEmpty, reason: "week 1's Arena opens today");
    final weekOneHeroes = [for (final h in game.weeklyHeroes) h.card.id];
    expect(weekOneHeroes, isNotEmpty);
    while (game.day < 14) {
      await game.advanceDay();
    }
    expect(await game.campaignWorlds(), isEmpty, reason: "the last day of week 1's Arena");
    await game.advanceDay();
    expect(game.arenaWinners, isNotEmpty);
    final worlds = await game.campaignWorlds();
    expect(worlds, hasLength(1));
    final world = worlds.single;
    expect(world.number, 1);
    expect(world.title, startsWith('Week 1 · '));
    expect(world.stages, isNotEmpty);
    expect(world.stages.length, lessThanOrEqualTo(7));
    final fought = {
      for (final stage in world.stages) ...[
        for (final f in stage.fights)
          for (final foe in f.foes) foe.card.id,
        for (final g in stage.gallery) g.card.id,
      ],
    };
    for (final id in weekOneHeroes) {
      expect(fought, isNot(contains(id)), reason: 'weekly heroes are left out');
    }
    for (final winner in game.arenaWinners) {
      expect(fought, isNot(contains(winner.card.id)), reason: 'Arena winners are left out');
    }
    for (final stage in world.stages) {
      expect(stage.fights.length, inInclusiveRange(Campaign.minFights, Campaign.maxFights));
      expect({for (final s in world.stages) s.theme}, hasLength(world.stages.length), reason: 'one stage per theme');
    }

    // Frozen: the same world a week later, next to the new one.
    for (var i = 0; i < 7; i++) {
      await game.advanceDay();
    }
    final later = await game.campaignWorlds();
    expect(later.map((w) => w.number), [2, 1], reason: 'newest first');
    expect(later.last.name, world.name);
    expect(
      [for (final s in later.last.stages) s.fights.map((f) => f.foes.map((foe) => foe.card.id).join('+')).join(', ')],
      [for (final s in world.stages) s.fights.map((f) => f.foes.map((foe) => foe.card.id).join('+')).join(', ')],
    );
  });

  test('starting on day 15, the first world is open', () async {
    final game = MockGameSession(seed: 1);
    await game.startOnDayFifteen('Pat');
    expect(game.day, 15);
    expect(game.arenaWinners, isNotEmpty);
    final worlds = await game.campaignWorlds();
    expect(worlds.map((w) => w.number), [1]);
    expect(worlds.single.stages, hasLength(7), reason: 'every theme, borrowing where it has too few');
  });

  test('speed mode has no campaign', () async {
    final game = await launchedGame(speed: true, day: 3);
    expect(game.hasCampaign, isFalse);
    expect(await game.campaignWorlds(), isEmpty);
  });

  test('a stage: each hero once, a loss ends the attempt, a clear earns a pull and medals once', () async {
    final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
    var world = (await game.campaignWorlds()).single;
    final stage = world.stages.first;

    // A single basic hero can't beat a challenger's 3 ★ or more.
    final basic = OwnedCard(
      CharacterCard(
        id: 'b',
        subject: 'Kim',
        title: 'Basic',
        rarity: Rarity.basic,
        prompt: '',
        artist: 'Kim',
        sketch: doodle,
      ),
    );
    var result = await game.campaignFight(world, stage, [basic]);
    expect(result.fight.fightersWin, isFalse);
    world = result.world;
    expect(world.progressOf(stage).failed, isTrue);
    await expectLater(game.campaignFight(world, stage, game.team(world, stage)), throwsArgumentError);
    world = await game.campaignRetry(world, stage);
    expect(world.progressOf(stage).attempt, isEmpty);
    if (world.stages.length > 1) expect(world.isOpen(world.stages[1]), isFalse);

    // Win every fight with fresh legends; a hero that fought can't again.
    final pulls = game.tickets;
    final stars = game.stars;
    for (var i = 0; i < stage.fights.length; i++) {
      final used = world.progressOf(stage).used;
      if (used.isNotEmpty) {
        final veteran = game.collection.firstWhere((o) => used.contains(o.card.id));
        await expectLater(game.campaignFight(world, stage, [veteran]), throwsArgumentError);
      }
      final team = game.team(world, stage);
      expect(team, isNotEmpty, reason: 'every fight can be won under ${stage.rule}');
      result = await game.campaignFight(world, stage, team);
      expect(result.fight.fightersWin, isTrue);
      world = result.world;
    }
    expect(result.cleared, isTrue);
    expect(result.pulls, Campaign.stagePulls);
    expect(game.tickets, pulls + Campaign.stagePulls);
    expect(game.stars, stars + result.stars);
    expect(world.progressOf(stage).cleared, isTrue);
    expect(world.progressOf(stage).attempt, isEmpty, reason: 'ready to play again');
    if (world.stages.length > 1) expect(world.isOpen(world.stages[1]), isTrue);

    // Again: no pull, no medal twice.
    for (var i = 0; i < stage.fights.length; i++) {
      result = await game.campaignFight(world, stage, game.team(world, stage));
      world = result.world;
    }
    expect(result.cleared, isTrue);
    expect(result.pulls, 0);
    expect(result.medals, isEmpty, reason: 'the same team earns no new medal');
  });

  test('the risky ways: their rewards count in the attempt and the boss fight', () async {
    final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
    var world = (await game.campaignWorlds()).single;
    final stage = world.stages.first;
    expect(stage.rule, isNotNull);
    var rallies = 0;
    for (var i = 0; i < stage.fights.length; i++) {
      final risky = stage.riskyAt(i);
      final team = game.team(world, stage, risky: risky != null);
      expect(team, isNotEmpty);
      final result = await game.campaignFight(world, stage, team, risky: risky != null);
      expect(result.fight.fightersWin, isTrue);
      expect(result.fight.companions.length, stage.fightAt(i, risky: risky != null).foes.length - 1);
      if (i == stage.fights.length - 1) {
        expect(result.fight.rallyStars, rallies * CampaignReward.rallyStars, reason: 'the boss fight is rallied');
        expect(result.cleared, isTrue);
        break;
      }
      world = result.world;
      final progress = world.progressOf(stage);
      expect(progress.rewards[i], risky?.reward);
      if (risky?.reward == CampaignReward.rally) rallies++;
      final freed = risky?.reward == CampaignReward.secondWind;
      for (final hero in team) {
        expect(progress.used.contains(hero.card.id), !freed, reason: freed ? 'a second wind' : 'used');
      }
      expect(progress.rallyStars, rallies * CampaignReward.rallyStars);
    }
  });
}
