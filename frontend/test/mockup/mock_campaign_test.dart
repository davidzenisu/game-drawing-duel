import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A mockup game with extra heroes of every player: four legends and two
/// of every other rarity, enough to win any campaign fight, bosses too.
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
  /// [world] (with its boss's ability in the boss fight), none of them used
  /// in this attempt: the strongest ones, one at a time, until it wins.
  /// Empty if none does.
  List<OwnedCard> team(CampaignWorld world, CampaignStage stage) {
    final progress = world.progressOf(stage);
    final index = progress.attempt.length;
    final fight = stage.fights[index];
    final ability = index == stage.fights.length - 1 ? stage.ability : null;
    final subjects = [for (final f in fight.foes) f.card.subject];
    const most = 4;
    // What a hero brings, its win-rate stars and the challengers' against
    // it counted in.
    final rates = world.winRates;
    int worth(OwnedCard o) {
      final mine = o.card.subject;
      final net = subjects.fold(
        0,
        (sum, s) => sum + rates.extraStars(mine, s) - rates.extraStars(s, mine),
      );
      final theirs = subjects.fold(0, (sum, s) => sum + rates.extraStars(s, mine));
      return o.card.rarity.stars + net + (ability?.heroStars(o.card, theirs: theirs) ?? 0);
    }

    final candidates = [
      for (final o in _extra)
        if (!progress.used.contains(o.card.id)) o,
    ]..sort((a, b) => worth(b).compareTo(worth(a)));
    final picked = <OwnedCard>[];
    for (final o in candidates) {
      if (picked.length >= most) break;
      if (picked.any((p) => p.card.subject == o.card.subject) ||
          subjects.contains(o.card.subject)) {
        continue;
      }
      picked.add(o);
      final preview = Campaign.fight(
        id: 'p',
        owner: you,
        day: day,
        world: world,
        fight: fight,
        fighters: picked,
        ability: ability,
      );
      if (preview.fightersWin) return picked;
    }
    return const [];
  }
}

void main() {
  test(
    'a world opens once the Arena of its week is decided, without its crowned challengers',
    () async {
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
      expect(world.subtitle, 'Week 1');
      final winner = game.arenaWinners.first.card;
      expect(world.presenter?.id, winner.id, reason: "the week's first Arena winner presents it");
      expect(world.title, '${winner.subject} presents: ${world.name} with ${winner.title}');
      expect(
        {for (final s in world.stages) s.theme},
        {DailyTheme.snow, DailyTheme.jungle, DailyTheme.space, DailyTheme.castle},
        reason: 'a stage for each day week 1 had fights: Thursday (day 4) to Sunday',
      );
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
        expect(
          {for (final s in world.stages) s.theme},
          hasLength(world.stages.length),
          reason: 'one stage per theme',
        );
      }

      // Frozen: the same world a week later, next to the new one.
      for (var i = 0; i < 7; i++) {
        await game.advanceDay();
      }
      final later = await game.campaignWorlds();
      expect(later.map((w) => w.number), [2, 1], reason: 'newest first');
      expect(later.first.stages, hasLength(7), reason: 'week 2 had fights every day');
      expect(later.last.name, world.name);
      expect(
        [
          for (final s in later.last.stages)
            s.fights.map((f) => f.foes.map((foe) => foe.card.id).join('+')).join(', '),
        ],
        [
          for (final s in world.stages)
            s.fights.map((f) => f.foes.map((foe) => foe.card.id).join('+')).join(', '),
        ],
      );
    },
  );

  test('starting on day 15, the first world is open', () async {
    final game = MockGameSession(seed: 1);
    await game.startOnDayFifteen('Pat');
    expect(game.day, 15);
    expect(game.arenaWinners, isNotEmpty);
    final worlds = await game.campaignWorlds();
    expect(worlds.map((w) => w.number), [1]);
    expect(worlds.single.stages, hasLength(4), reason: "week 1's fights are on days 4 to 7");
  });

  test('starting on day 22, the Trading Post is open with week 1\'s cards', () async {
    final game = MockGameSession(seed: 1);
    await game.startOnDayTwentyTwo('Pat');
    expect(game.day, 22);
    expect(game.weekOf(game.day), 4);
    expect((await game.campaignWorlds()).map((w) => w.number), [2, 1]);
    expect(game.tradingPost?.open, isTrue);
    expect(game.tradingPost?.packReady, isTrue, reason: "today's pack to open");
    final cards = await game.tradingPostCards();
    expect(cards.cards, isEmpty);
    expect(cards.calls, isNotEmpty, reason: "week 1's heroes call");
    expect((await game.cardAlbum()).where((e) => e.season == 1), isNotEmpty);
  });

  test('speed mode has no campaign', () async {
    final game = await launchedGame(speed: true, day: 3);
    expect(game.hasCampaign, isFalse);
    expect(await game.campaignWorlds(), isEmpty);
  });

  test(
    'a stage: each hero once, a loss ends the attempt, a clear earns a pull and medals once',
    () async {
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
      await expectLater(
        game.campaignFight(world, stage, game.team(world, stage)),
        throwsArgumentError,
      );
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
        expect(team, isNotEmpty, reason: 'every fight can be won, the boss with ${stage.ability}');
        result = await game.campaignFight(world, stage, team);
        expect(result.fight.fightersWin, isTrue);
        world = result.world;
      }
      expect(result.cleared, isTrue);
      expect(result.pulls, Campaign.stagePulls);
      // Given out with the clear.
      expect(game.tickets, pulls + Campaign.stagePulls);
      expect(game.stars, stars + result.stars);
      expect(world.progressOf(stage).cleared, isTrue);
      expect(
        result.cardPack,
        world.progressOf(stage).medals.length == CampaignMedal.values.length,
        reason: "all three medals give a card pack of the world's cards",
      );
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
      expect(result.cardPack, isFalse);
    },
  );

  test(
    'sharing a hero, and borrowing one for a stage: it fights as one of yours, once per stage',
    () async {
      final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
      var world = (await game.campaignWorlds()).single;
      final stage = world.stages.first;

      // Yours: one you own, or none.
      expect(game.campaignSharing.yours, isNull, reason: 'none until picked');
      final mine = game.collection.first;
      expect((await game.shareCampaignHero(mine)).yours!.hero.card.id, mine.card.id);
      expect((await game.shareCampaignHero(null)).yours, isNull);

      // The friends share theirs, each a different one.
      final others = game.campaignSharing.others;
      expect(others, isNotEmpty);
      expect(others.map((s) => s.owner.isYou), everyElement(isFalse));
      expect({for (final s in others) s.hero.card.id}, hasLength(others.length));
      final borrowable = others.firstWhere((s) => !s.owned);
      for (final owned in others.where((s) => s.owned)) {
        await expectLater(game.campaignSupport(world, stage, owned), throwsArgumentError);
      }

      world = await game.campaignSupport(world, stage, borrowable);
      expect(world.progressOf(stage).support?.owner.id, borrowable.owner.id);
      // It fights as one of yours, once per stage, and the support is locked
      // in once the attempt started.
      final challengers = {for (final f in stage.fights.first.foes) f.card.subject};
      final hero = world.progressOf(stage).support!.hero;
      final team = [
        if (!challengers.contains(hero.card.subject)) hero,
        ...game.team(world, stage).where((o) => o.card.subject != hero.card.subject).take(3),
      ];
      final result = await game.campaignFight(world, stage, team);
      world = result.world;
      expect(world.progressOf(stage).support?.owner.id, borrowable.owner.id);
      await expectLater(game.campaignSupport(world, stage, null), throwsArgumentError);
      if (team.contains(hero) && result.fight.fightersWin) {
        await expectLater(game.campaignFight(world, stage, [hero]), throwsArgumentError);
      }

      // A retry ends it.
      world = await game.campaignRetry(world, stage);
      expect(world.progressOf(stage).support, isNull);
    },
  );
}
