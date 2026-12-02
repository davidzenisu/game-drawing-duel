import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A mockup game with four extra legends of every player, enough to win
/// any campaign fight.
class RichGame extends MockGameSession {
  RichGame() : super(seed: 1, launchDate: firstMonday);

  late final List<OwnedCard> _legends = [
    for (final player in server.players)
      for (var i = 0; i < 4; i++)
        OwnedCard(
          CharacterCard(
            id: 'legend-${player.name}-$i',
            subject: player.name,
            title: 'Legend ${player.name} $i',
            rarity: Rarity.legend,
            prompt: '',
            artist: player.name,
            sketch: doodle,
          ),
        ),
  ];

  @override
  List<OwnedCard> get collection => [...super.collection, ..._legends];

  /// Four legends of different players, none of them in [used].
  List<OwnedCard> team(Set<String> used) {
    final picked = <OwnedCard>[];
    for (final o in _legends) {
      if (used.contains(o.card.id) || picked.any((p) => p.card.subject == o.card.subject)) continue;
      picked.add(o);
      if (picked.length == 4) break;
    }
    return picked;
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
    await expectLater(game.campaignFight(world, stage, game.team(const {})), throwsArgumentError);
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
      result = await game.campaignFight(world, stage, game.team(used));
      expect(result.fight.fightersWin, isTrue);
      world = result.world;
    }
    expect(result.cleared, isTrue);
    expect(result.pulls, Campaign.stagePulls);
    expect(result.medals, isNot(contains(CampaignMedal.photoFinish)), reason: 'four legends win by more');
    expect(game.tickets, pulls + Campaign.stagePulls);
    expect(game.stars, stars + result.stars);
    expect(world.progressOf(stage).cleared, isTrue);
    expect(world.progressOf(stage).attempt, isEmpty, reason: 'ready to play again');
    if (world.stages.length > 1) expect(world.isOpen(world.stages[1]), isTrue);

    // Again: no pull, no medal twice.
    for (var i = 0; i < stage.fights.length; i++) {
      result = await game.campaignFight(world, stage, game.team(world.progressOf(stage).used));
      world = result.world;
    }
    expect(result.cleared, isTrue);
    expect(result.pulls, 0);
    expect(result.medals, isEmpty, reason: 'the same team earns no new medal');
  });
}
