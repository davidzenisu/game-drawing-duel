import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/content.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/gacha.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/mockup/demo_days.dart';
import 'package:frontend/mockup/mock_game_session.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/setup_plan.dart';
import 'package:frontend/game/rules/upgrades.dart';

import '../helpers.dart';

void main() {
  test('starting on season 2 jumps to week 7, with season 2\'s themes', () async {
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
    await game.startOnSeasonTwo('Pat');
    expect(game.phase, GamePhase.daily);
    expect(game.day, 50);
    expect((game.weekOf(game.day), game.seasonOf(game.day)), (7, 2));
    expect(game.theme, DailyTheme.sunken, reason: 'season 2\'s Monday');
    expect(game.themeOfDay(49), DailyTheme.castle, reason: 'season 1\'s last Sunday');
    expect(game.themeOfDay(56), DailyTheme.candy);
    // Today's prompt is for the challenger fought in 3 days: Thursday's.
    expect(game.promptTheme, DailyTheme.temple);
  });

  test('starting on day 8 jumps to the Monday after a first week', () async {
    // A Wednesday: the first week ran from Monday a week before.
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
    await game.startOnDayEight('Pat');
    expect(game.phase, GamePhase.daily);
    expect((game.server.isSpeed, game.server.isTest, game.server.isAdmin), (false, false, true));
    expect(game.server.players, hasLength(6));
    expect(game.you.name, 'Pat');
    expect(game.day, 8);
    expect(game.theme, DailyTheme.forest, reason: 'day 8 is a Monday');

    // Last week is over: ranked and its heroes in the pool; no win rates
    // before the first Arena is over.
    expect((await game.weekRanking())!.day, 7);
    expect(game.weeklyHeroes, isNotEmpty);
    expect(game.pool.map((c) => c.id), containsAll(game.weeklyHeroes.map((h) => h.card.id)));
    final rates = (await game.winRates())!;
    expect((rates.fromDay, rates.toDay), (1, 7));
    expect(rates.rates, isEmpty);
    // You led the Addict streak: its trophy waits on the notification board.
    final trophy = game.gifts.singleWhere((g) => g.message.startsWith('Trophy: '));
    expect(trophy.message, 'Trophy: Addict in week 0!');
    expect((trophy.pulls, trophy.stars), (0, StarRewards.weekStat));
    final last = (await game.playerStats(StatPeriod.lastWeek))!;
    final addict = last.stats.firstWhere((s) => s.kind == PlayerStatKind.busyStreak);
    expect(
      addict.players.firstWhere((p) => p.player.isYou),
      isA<PlacedPlayer>().having((p) => p.first, 'first', true),
    );
    final stars = game.stars;
    await game.acceptGift(trophy);
    expect(game.stars, stars + StarRewards.weekStat);
    // Today is yours to play: every step.
    expect(game.yourPrompt, isNull);
    expect(game.promptToDraw, isNotNull);
    expect(game.boostTargets, hasLength(Boost.challengers));
    expect(game.fightChallenger, isNotNull);
    expect(game.yourFight, isNull);
    // Sunday's fighters rest: the rarest a few days, the plainest of
    // another player (not the challenger's) less.
    final rest = game.restDays.values.toList()..sort();
    expect(rest, hasLength(2));
    expect(rest.last, Rarity.legend.restDays);
    expect(rest.first, lessThan(Rarity.legend.restDays));
    expect(game.availableFighters, isNotEmpty);
  });

  test("last week's counts add up to what's behind them, like online", () async {
    final game = await launchedGame(launchDate: firstMonday);
    expect(await game.playerWeek(game.you), isNull, reason: 'before the first week is over');
    for (var day = 1; day < 15; day++) {
      await game.advanceDay();
    }
    final last = (await game.playerStats(StatPeriod.lastWeek))!;
    final ranking = (await game.weekRanking())!;
    int count(PlayerStatKind kind, Player player) => last.stats
        .firstWhere((s) => s.kind == kind)
        .players
        .firstWhere((p) => p.player.id == player.id)
        .value!;
    var fights = 0;
    var lost = 0;
    var byChance = 0;
    var hurries = 0;
    for (final player in game.server.players) {
      final week = (await game.playerWeek(player))!;
      expect((week.fromDay, week.toDay), (last.fromDay, last.toDay));
      // Every fight of theirs, by day: Giant Slayer counts the ones won with
      // fighters they picked.
      expect(week.fights, isNotEmpty);
      expect(week.countedFights.length, count(PlayerStatKind.mostWins, player));
      expect(week.fights.every((f) => f.owner.id == player.id), isTrue);
      expect([for (final f in week.fights) f.day], [for (final f in week.fights) f.day]..sort());
      expect(week.fights.every((f) => f.day >= week.fromDay && f.day <= week.toDay), isTrue);
      expect(week.hurries.length, count(PlayerStatKind.mostHurried, player));
      expect(
        week.hurries.every((h) => h.sender.id != player.id),
        isTrue,
        reason: 'nobody hurries themselves',
      );
      expect([for (final h in week.hurries) h.day], [for (final h in week.hurries) h.day]..sort());
      expect(
        ranking.challengers
            .where((c) => c.card.artist == player.name)
            .fold(0, (sum, c) => sum + c.boostStars),
        count(PlayerStatKind.mostBoosted, player),
      );
      expect(
        ranking.challengers
            .where((c) => !c.defaultPrompt && c.promptAuthor?.id == player.id)
            .fold(0, (sum, c) => sum + c.boostStars),
        count(PlayerStatKind.mostPrompted, player),
      );
      fights += week.countedFights.length;
      lost += week.fights.where((f) => !f.fightersWin).length;
      byChance += week.fights.where((f) => f.byChance).length;
      hurries += week.hurries.length;
    }
    expect(fights, greaterThan(0));
    expect(lost, greaterThan(0), reason: 'lost fights show too');
    expect(byChance, greaterThan(0), reason: 'and fights by chance');
    expect(hurries, greaterThan(0));
  });

  test(
    "the Arena: last week's challengers, the pack's stars, then its winners on the Arena banner",
    () async {
      final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
      await game.startOnDayEight('Pat');
      final heroes = {for (final h in game.weeklyHeroes) h.card.id};
      final status = game.arena!;
      expect((status.week, status.endsOn, status.votesToday, status.pack), (7, 14, 0, Arena.pack));
      expect(game.bannerOpen(GachaBanner.arena), isFalse, reason: 'no Arena decided yet');

      final stars = game.stars;
      var round = await game.arenaRound();
      expect(round.next, isNotNull, reason: 'the next matchup comes along, to show below');
      expect(samePair(round.matchup, round.next), isFalse);
      final seen = <String>{};
      for (var vote = 1; vote <= Arena.pack; vote++) {
        final (first, second) = round.matchup!;
        expect(
          heroes.intersection({first.id, second.id}),
          isEmpty,
          reason: 'not the weekly heroes',
        );
        expect([first.artist, second.artist], isNot(contains('Pat')), reason: 'never your own');
        final pair = ([first.id, second.id]..sort()).join();
        expect(seen.add(pair), isTrue, reason: 'each pair once');
        round = await game.arenaVote(first, second, winner: vote.isEven ? first : null);
        expect(game.stars, stars + (vote == Arena.pack ? Arena.packStars : 0));
      }
      expect(round.status!.rewarded, isTrue);
      expect(game.arena!.packLeft, 0);

      // The Arena is decided the Monday after its week of votes.
      while (game.day < 15) {
        await game.advanceDay();
      }
      final winners = game.arenaWinners;
      expect(
        [for (final w in winners) (w.place, w.card.rarity, w.week)],
        [(1, Rarity.legend, 7), (2, Rarity.hero, 7), (3, Rarity.adventurer, 7)],
      );
      expect(heroes.intersection({for (final w in winners) w.card.id}), isEmpty);
      expect(game.pool.map((c) => c.id), containsAll(winners.map((w) => w.card.id)));
      expect(game.arenaRateUp, {for (final w in winners) w.card.id});
      expect(game.bannerOpen(GachaBanner.arena), isTrue);
      final ranking = (await game.arenaRanking())!;
      expect([for (final r in ranking.winners) r.card.id], [for (final w in winners) w.card.id]);
      expect(game.arena!.week, 14, reason: "this week's Arena holds last week's challengers");

      final pulled = await game.pull(1, banner: GachaBanner.arena, topUp: true);
      expect(pulled, hasLength(1));
    },
  );

  test('you can go by another name on a server, and rename your account', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.rename(' Patricia ');
    expect((game.accountName, game.you.name), ('Patricia', 'Patricia'));
    await game.createServer(['Sam', 'Robin', 'Kim', 'Jo'], yourName: 'Trish');
    expect(game.server.players.first.name, 'Trish');
    expect(game.you.name, 'Trish');
    // Renaming the account leaves the server's name alone.
    await game.rename('Pia');
    expect((game.accountName, game.you.name), ('Pia', 'Trish'));
  });

  test('creating a server generates a 6-digit code and an admin roster', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    expect(game.phase, GamePhase.lobby);
    expect(game.server.code, matches(RegExp(r'^\d{6}$')));
    expect(game.server.isAdmin, isTrue);
    expect(game.server.players.first.isYou, isTrue);
    expect(game.server.everyoneJoined, isFalse);
  });

  test('joining a server claims a seat from the prepopulated roster', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    final preview = await game.previewServer('123456');
    final roster = preview.players;
    expect(roster.length, inInclusiveRange(SetupPlan.minPlayers, SetupPlan.maxPlayers));
    final seat = roster.firstWhere((p) => p.name == 'Pat');
    expect(preview.joined, contains(roster.first.id));
    expect(preview.joined, isNot(contains(seat.id)));
    await game.joinServer(preview, seat);
    expect(game.you.id, seat.id);
    expect(game.server.isAdmin, isFalse);
    expect(game.server.players.where((p) => p.isYou), hasLength(1));
  });

  test('when you joined, the simulated admin starts once everyone is there', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    final preview = await game.previewServer('123456');
    await game.joinServer(preview, preview.players.firstWhere((p) => p.name == 'Pat'));
    expect(game.server.canStart, isFalse);
    while (game.phase == GamePhase.lobby) {
      await game.refreshServer();
    }
    expect(game.server.everyoneJoined, isTrue);
    expect(game.phase, GamePhase.setup);
    expect(game.assignments, hasLength(SetupPlan.drawingsPerPlayer(game.server.players.length)));
    expect(
      game.assignments.map((a) => a.hint),
      everyElement(isNotNull),
      reason: 'a starter prompt each',
    );
  });

  test('a test session sets up the players who joined with the short prompts', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim'], isTest: true);
    await game.refreshServer();
    expect(game.server.artists.map((p) => p.name), ['Pat', 'Alex']);
    await game.startSetup();
    expect(game.assignments.map((a) => a.prompt), SetupPlan.testPrompts);
    final subjects = game.assignments.map((a) => a.subject.name).toSet();
    expect(subjects, hasLength(3), reason: 'different players');
    expect(subjects, isNot(contains('Pat')));
    for (final assignment in game.assignments) {
      await game.submitSetupDrawing(assignment, doodle, 'Title');
    }
    await game.launch();
    expect(
      game.pool,
      hasLength(2 * SetupPlan.testPrompts.length),
      reason: 'only Pat and Alex drew',
    );
  });

  test('changed Christmas hints are handed out on the Christmas days', () async {
    // Day 1 is December 23.
    final game = await launchedGame(launchDate: DateTime.utc(2026, 12, 23, 12));
    for (final entry in await game.contentEntries(HintPool.christmas)) {
      await game.retireContent(entry);
    }
    await game.addContent(HintPool.christmas, const [
      HintDraft(text: 'a carol singer', premadeTitle: 'Caroller'),
    ]);
    expect(game.promptHint, isNot('a carol singer'));
    await game.advanceDay();
    expect(game.promptHint, 'a carol singer');
    // Without any left, the theme's follow.
    await game.retireContent((await game.contentEntries(HintPool.christmas)).single);
    await game.advanceDay();
    final usual = await game.contentEntries(HintPool.of(game.promptTheme));
    expect(usual.map((e) => e.text), contains(game.promptHint));
  });

  test('the mockup adds content in batches, whole or not at all', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    final before = (await game.contentEntries(HintPool.snow)).length;
    final added = await game.addContentBatch(const [
      ThemedHintDraft(pool: HintPool.snow, text: ' a skier ', premadeTitle: 'Slope Lord'),
      ThemedHintDraft(pool: HintPool.volcano, text: 'a skier', premadeTitle: 'Lava Skier'),
    ]);
    expect(added.added.map((e) => (e.pool, e.text)), [
      (HintPool.snow, 'a skier'),
      (HintPool.volcano, 'a skier'),
    ]);
    expect(await game.contentEntries(HintPool.snow), hasLength(before + 1));
    await expectLater(
      game.addContentBatch([
        const ThemedHintDraft(pool: HintPool.snow, text: 'a skater', premadeTitle: 'Ice Lord'),
        ThemedHintDraft(pool: HintPool.snow, text: 'a long one', premadeTitle: 'x' * 61),
      ]),
      throwsArgumentError,
    );
    await expectLater(
      game.addContentBatch(const [
        ThemedHintDraft(pool: HintPool.snow, text: 'a skater', premadeTitle: 'A'),
        ThemedHintDraft(pool: HintPool.snow, text: 'A Skater', premadeTitle: 'B'),
      ]),
      throwsArgumentError,
    );
    expect(await game.contentEntries(HintPool.snow), hasLength(before + 1));

    final starters = await game.addSetupHintsBatch(const [
      SetupHintDraft(prompt: SetupPrompt.mage, text: 'their sidekick'),
      SetupHintDraft(prompt: SetupPrompt.rogue, text: 'their sidekick'),
    ]);
    expect(starters.added.map((e) => e.prompt), [SetupPrompt.mage, SetupPrompt.rogue]);
    await expectLater(
      game.addSetupHintsBatch(const [SetupHintDraft(prompt: SetupPrompt.mage, text: ' ')]),
      throwsArgumentError,
    );
  });

  test('the mockup gives out the starter prompts as edited', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    final basics = await game.setupHints(SetupPrompt.basic);
    expect(basics, isNotEmpty);
    for (final entry in basics) {
      await game.retireSetupHint(entry);
    }
    final added = await game.addSetupHints(SetupPrompt.basic, const [
      ' them on a Sunday ',
      'Them on a Sunday',
    ]);
    expect(added.added.single.text, 'them on a Sunday');
    expect(added.skipped, ['Them on a Sunday']);
    expect((await game.setupHints(SetupPrompt.basic)).map((e) => e.text), ['them on a Sunday']);

    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    await game.startSetup();
    final basic = game.assignments.where((a) => a.prompt == SetupPrompt.basic);
    expect(basic, isNotEmpty);
    expect(basic.map((a) => a.hint), everyElement('them on a Sunday'));
  });

  test('a speed mode session: two drawings each, prompts on three days, over after six', () async {
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 10, 3, 12));
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim'], speed: true);
    expect(game.server.isSpeed, isTrue);
    while (!game.server.everyoneJoined) {
      await game.refreshServer();
    }
    await game.startSetup();
    expect([for (final a in game.assignments) a.prompt.rarity], [Rarity.basic, Rarity.legend]);
    for (final assignment in game.assignments) {
      await game.submitSetupDrawing(assignment, doodle, 'Title');
    }
    await game.launch();
    expect(await game.weekRanking(), isNull, reason: 'not before the session is over');
    expect(await game.winRates(), isNull, reason: 'speed mode has no win rates');
    expect(
      game.collection.map((o) => o.card.rarity),
      everyElement(Rarity.basic),
      reason: 'you keep your basic one',
    );
    expect(game.pool, hasLength(10));

    for (var day = 1; day <= SpeedMode.days.length; day++) {
      expect(game.day, day);
      expect(game.promptsToday, day <= SpeedMode.lastPromptDay, reason: 'day $day');
      expect(
        game.canSendHurry,
        day <= SpeedMode.lastPromptDay,
        reason: 'day $day: a drawing tomorrow',
      );
      if (!game.promptsToday) {
        await expectLater(game.submitPrompt('Late', game.promptCandidates.first), throwsStateError);
      }
      expect(game.sessionOver, isFalse);
      // Your basic one rests the day after its fight, and you pull nothing.
      if (game.fightChallenger != null &&
          game.yourFight == null &&
          game.availableFighters.isNotEmpty) {
        final tickets = game.tickets;
        await game.submitFighters([game.availableFighters.first]);
        final fight = game.yourFight!;
        // A win earns a pull per challenger star.
        expect(game.pullsForWin(fight), fight.challengerStars);
        expect(game.tickets, tickets + (fight.fightersWin ? fight.challengerStars : 0));
      }
      await game.advanceDay();
    }
    expect(game.sessionOver, isTrue);
    expect(game.hasOpenSteps, isFalse);
    expect(game.canAdvanceDay, isFalse);
    expect(game.weeklyHeroes, isEmpty, reason: 'no weekly finale, even past a Sunday');

    // Every challenger of the session is ranked, most stars first: four a
    // day drawn on days 2 to 4, after the prompt days.
    final ranking = (await game.weekRanking())!;
    expect(ranking.day, SpeedMode.days.length);
    expect(ranking.challengers, hasLength(3 * 4));
    expect(ranking.challengers.map((r) => r.card.day).toSet(), {2, 3, 4});
    final stars = [for (final r in ranking.challengers) r.stars];
    expect(stars, [...stars]..sort((a, b) => b.compareTo(a)));
    expect(stars.first, greaterThan(stars[1]), reason: 'a clear winner');
  });

  test('cancelling the server returns to creating one', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    await game.startSetup();
    await game.submitSetupDrawing(game.assignments.first, doodle, 'Basic');
    await game.cancelServer();
    expect(game.phase, GamePhase.server);
    expect(game.assignments, isEmpty);
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    await game.startSetup();
    expect(game.setupDrawing(game.assignments.first), isNull, reason: 'a fresh setup');
  });

  test('cancelling a running game throws it away', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    Future<void> launchGame() async {
      await game.createServer(['Alex', 'Sam', 'Robin', 'Kim'], isTest: true);
      await game.startSetup();
      for (final assignment in game.assignments) {
        await game.submitSetupDrawing(assignment, doodle, 'Title');
      }
      await game.launch();
    }

    await launchGame();
    final pool = game.pool.length;
    await game.pull(1);
    await game.cancelServer();
    expect(game.phase, GamePhase.server);
    expect(game.pool, isEmpty);
    expect(game.collection, isEmpty);

    await launchGame();
    expect(game.pool, hasLength(pool));
    expect(game.gachaStatus.totalPulls, 0);
  });

  test('during the setup, the simulated friends finish one at a time', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    await game.startSetup();
    await game.refreshServer();
    await game.refreshServer();
    expect(game.server.setupDone, hasLength(2));
    expect(game.waitingForLaunch, isFalse);
    for (final assignment in game.assignments) {
      await game.submitSetupDrawing(assignment, doodle, 'Title');
    }
    await game.launch();
    expect(game.server.setupDone, hasLength(5), reason: 'everyone finishes at the launch');
    expect(game.phase, GamePhase.daily);
  });

  test('the alter unlocks after the basic drawing', () async {
    final game = MockGameSession(seed: 1);
    await game.signUp('Pat');
    await game.createServer(['Alex', 'Sam', 'Robin', 'Kim']);
    await game.startSetup();
    final alter = game.assignments.firstWhere((a) => a.prompt == SetupPrompt.alter);
    expect(game.isUnlocked(alter), isFalse);
    await game.submitSetupDrawing(game.assignments.first, doodle, 'Basic');
    expect(game.isUnlocked(alter), isTrue);
  });

  test('launching fills the pool, the rosters and starts day 1', () async {
    final game = await launchedGame();
    final players = game.server.players.length;
    final launchPool = SetupPlan.poolAtLaunch(players).values.reduce((a, b) => a + b);
    expect(game.phase, GamePhase.daily);
    expect(game.day, 1);
    expect(game.tickets, GachaMachine.launchBonus);
    expect(game.pool, hasLength(launchPool));
    // Your own setup drawings land in your roster.
    expect(
      game.collection.map((o) => o.card.id),
      unorderedEquals(game.assignments.map((a) => a.id)),
    );
  });

  test('day 1 only unlocks the prompt step', () async {
    final game = await launchedGame();
    expect(game.yourPrompt, isNull);
    expect(game.promptCandidates.where((p) => p.isYou), isEmpty);
    expect(game.promptToDraw, isNull);
    expect(game.fightChallenger, isNull);
    expect(game.boostTargets, isEmpty);
    await expectLater(game.submitPrompt('Myself', game.you), throwsArgumentError);
    final subject = game.promptCandidates.last;
    await game.submitPrompt('Sunburnt', subject);
    expect(game.yourPrompt?.title, 'Sunburnt');
    expect(game.yourPrompt?.subject, subject);
    expect(game.yourPrompt?.theme, game.promptTheme);
  });

  test('a prompt for one of the players picked least this week earns a star more', () async {
    final game = await launchedGame(launchDate: firstMonday);
    expect(game.leastPicked, isEmpty, reason: "none on a week's first day");
    var rewarded = 0;
    while (game.day < 8) {
      await game.advanceDay();
      if (game.day == 8) break;
      final least = game.leastPicked;
      expect(least.length, lessThanOrEqualTo(StarRewards.leastPickedMax));
      expect(least.where((p) => p.isYou), isEmpty);
      if (least.isEmpty) continue;
      final before = game.stars;
      await game.submitPrompt('Bonus', least.first);
      expect(game.stars - before, StarRewards.prompt + StarRewards.leastPicked);
      rewarded++;
    }
    expect(rewarded, greaterThan(0));
    expect(game.leastPicked, isEmpty, reason: 'day 8 starts the next week');

    final speed = await launchedGame(speed: true, day: 2);
    expect(speed.leastPicked, isEmpty, reason: 'speed mode has no weeks');
  });

  test('the 4 day loop: prompt, draw, boost and fighters', () async {
    final game = await launchedGame();
    final you = game.you;

    // Day 1: write a prompt, for stars.
    final hint = game.promptHint;
    expect(game.stars, 0);
    await game.submitPrompt('Sunburnt', game.promptCandidates.first);
    expect(game.stars, StarRewards.prompt);
    expect(game.yourPrompt?.hint, hint);

    // Day 2: draw someone else's prompt from yesterday, with its description.
    await game.advanceDay();
    final toDraw = game.promptToDraw!;
    expect(toDraw.author.isYou, isFalse);
    // With the question its canned title answers, as online.
    expect(toDraw.question, startsWith('Who is a challenger '));
    expect(toDraw.day, 1);
    expect(toDraw.subject.id, isNot(you.id));
    final tickets = game.tickets;
    await game.submitChallenger(doodle);
    expect(game.tickets, tickets + 1);
    expect(game.stars, StarRewards.prompt + StarRewards.challenger, reason: 'and stars');
    expect(game.yourChallenger?.title, toDraw.title);
    final drawn = game.yourChallenger!;
    await game.submitChallenger(doodle);
    expect(game.tickets, tickets + 1, reason: 'one challenger per day');
    await game.submitPrompt('Day two prompt', game.promptCandidates.first);

    // Day 3: spread boost stars across yesterday's challengers, never your
    // own; no fights yet.
    await game.advanceDay();
    expect(game.fightChallenger, isNull);
    final targets = game.boostTargets;
    expect(targets, hasLength(Boost.challengers));
    for (final target in targets) {
      expect(target.challenger.day, 2);
      expect(target.challenger.artist, isNot(you.name));
      expect(target.stars, 0);
    }
    expect(
      targets.first.challenger.title,
      'Sunburnt',
      reason: 'a friend drew your prompt from day 1',
    );
    expect((game.canBoost, game.boostStarsLeft), (true, Boost.stars));
    await game.setBoosts({targets.first.challenger.id: 2});
    expect(game.boostTargets.first.stars, 2);
    expect(game.boostStarsLeft, 1);
    await expectLater(game.setBoosts({targets.first.challenger.id: 4}), throwsArgumentError);
    await expectLater(
      game.setBoosts({targets.first.challenger.id: 2, targets.last.challenger.id: 2}),
      throwsArgumentError,
    );
    await game.setBoosts({targets.first.challenger.id: 1, targets.last.challenger.id: 2});
    expect(game.canBoost, isFalse, reason: 'all stars given');

    // Day 4: fight a challenger drawn two days ago, not one you boosted; the
    // stars decide right away.
    await game.advanceDay();
    final challenger = game.fightChallenger!;
    expect(challenger.day, 2);
    expect(challenger.artist, isNot(you.name));
    expect(targets.map((t) => t.challenger.id), isNot(contains(challenger.id)));
    await expectLater(game.submitFighters(game.collection.take(5).toList()), throwsArgumentError);
    final ticketsBefore = game.tickets;
    final starsBefore = game.stars;
    final team = oneEach(game.availableFighters);
    await game.submitFighters(team);
    // A win's rewards are held while One more is offered, until you stop.
    expect(game.rewardsHeld, game.yourFight!.fightersWin);
    expect(game.oneMoreChallenger != null, game.yourFight!.fightersWin);
    await game.declineOneMore();
    expect(game.oneMoreChallenger, isNull);
    final fight = game.yourFight!;
    // A win earns a pull and the stars it was won by, at most 5.
    expect(game.tickets, ticketsBefore + (fight.fightersWin ? 1 : 0));
    expect(
      game.stars - starsBefore,
      fight.fightersWin ? min(5, fight.fighterTotal - fight.challengerTotal) : 0,
    );
    expect(fight.fighters, hasLength(team.length));
    expect(fight.fighterStars, Stars.ofTeam(fight.fighters.map((f) => f.card.rarity)));
    expect(fight.fightersWin, fight.fighterStars > Stars.ofChallenger(fight.boostStars));
    expect(game.challengers.map((c) => c.card.id), contains(drawn.id));
  });

  test('without a title yesterday, you draw the premade one standing in for yours', () async {
    final game = await launchedGame();
    final hint = game.promptHint;
    await game.advanceDay();
    final toDraw = game.promptToDraw!;
    expect((toDraw.author.isYou, toDraw.premade, toDraw.yourOwnPremade), (true, true, true));
    expect(toDraw.subject.isYou, isFalse, reason: 'never of yourself');
    expect(toDraw.hint, hint, reason: 'the title of the hint you got');
    expect(toDraw.day, 1);
    await game.submitPrompt('Written', game.promptCandidates.first);
    await game.advanceDay();
    expect(game.promptToDraw!.author.isYou, isFalse, reason: "with one, a friend's");
    expect(game.promptToDraw!.yourOwnPremade, isFalse);
  });

  test("a premade prompt portrays a friend nobody's challenger portrays that day", () async {
    final game = await launchedGame();
    final friends = game.server.players.where((p) => !p.isYou).length;
    expect(friends, greaterThan(DemoDays.slots), reason: 'always one left to pick');
    for (var day = 1; day < 5; day++) {
      await game.advanceDay();
      final premade = game.promptToDraw!;
      expect(premade.premade, isTrue);
      await game.submitChallenger(doodle);
      await game.advanceDay();
      // The friends' challengers drawn the same day, which you boost now.
      final portrayed = {for (final t in game.boostTargets) t.challenger.subject};
      expect(portrayed, isNot(contains(premade.subject.name)), reason: 'day ${day + 1}');
    }
  });

  test('the canned days are the same in every game', () async {
    Future<List<String>> dayFour(int seed) async {
      final game = await launchedGame(seed: seed);
      for (var day = 1; day < 4; day++) {
        await game.advanceDay();
      }
      final prompt = game.promptToDraw!;
      return [
        '${prompt.author.name}: ${prompt.title}',
        for (final t in game.boostTargets) '${t.challenger.id} ${t.challenger.title}',
        '${game.fightChallenger!.id} ${game.fightChallenger!.title}',
      ];
    }

    expect(await dayFour(1), await dayFour(2));
  });

  test('challengers stay out of the pool, only yours listed, with their record', () async {
    final game = await launchedGame();
    final pool = game.pool.length;
    await game.submitPrompt('Sunburnt', game.promptCandidates.first);
    await game.advanceDay();
    expect(game.challengers, isEmpty, reason: 'the others drew some, but you none');
    await game.submitChallenger(doodle);
    expect(game.pool, hasLength(pool), reason: 'challengers never join the gacha pool');
    expect(game.challengers.single.card, game.yourChallenger);
    final yours = game.yourChallenger!;

    // Day 3: not the ones you boost.
    await game.advanceDay();
    await game.setBoosts({game.boostTargets.first.challenger.id: 1});
    expect(game.challengers.map((c) => c.card), [yours]);

    // Day 4: nor the one you fight. Yours is fought too; its record counts
    // once the day is over.
    await game.advanceDay();
    await game.submitFighters(oneEach(game.availableFighters, 2));
    expect(game.challengers.map((c) => c.card), [yours]);
    expect(game.challengers.single.winRate, isNull, reason: 'counts tomorrow');

    await game.advanceDay();
    final record = game.challengers.single;
    expect(record.fights, 1);
    expect(record.wins, MockGameSession.challengerWins(yours.day) ? 1 : 0);
    expect(game.pool, hasLength(pool));
  });

  test('after a fight, characters rest a few days by their rarity, across weeks', () async {
    // A Thursday: day 4 is a Sunday, day 5 the next Monday.
    final game = await launchedGame(launchDate: DateTime.utc(2026, 10, 8, 12));
    for (var day = 1; day < LoopStep.fight; day++) {
      await game.advanceDay();
    }
    final rare = game.collection.where((o) => o.card.rarity != Rarity.basic).first;
    final basic = game.collection.firstWhere(
      (o) => o.card.rarity == Rarity.basic && o.card.subject != rare.card.subject,
    );
    await game.submitFighters([rare, basic]);
    expect(game.restDays, {
      rare.card.id: rare.card.rarity.restDays + 1,
      basic.card.id: 2,
    }, reason: 'they rest from tomorrow on: a day more');

    await game.advanceDay();
    expect(game.restDays, {
      rare.card.id: rare.card.rarity.restDays,
      basic.card.id: 1,
    }, reason: 'a new week too');
    expect(game.restDaysLeft(basic), 1);
    expect(game.availableFighters, isNot(contains(basic)));
    await expectLater(game.submitFighters([basic]), throwsArgumentError);

    await game.advanceDay();
    expect(game.availableFighters, contains(basic));
    expect(game.restDaysLeft(rare), rare.card.rarity.restDays - 1);
    for (var day = 0; day < rare.card.rarity.restDays - 1; day++) {
      await game.advanceDay();
    }
    expect(game.restDays, isEmpty);
  });

  test(
    "the fighters of a team each portray a different player, none of them the challenger's",
    () async {
      final game = await launchedGame(launchDate: firstMonday);
      for (var day = 1; day < LoopStep.fight; day++) {
        await game.advanceDay();
      }
      final ready = game.availableFighters;
      final first = ready.firstWhere(
        (o) => ready.where((t) => t.card.subject == o.card.subject).length > 1,
      );
      final twin = ready.firstWhere((o) => o != first && o.card.subject == first.card.subject);
      await expectLater(game.submitFighters([first, twin]), throwsArgumentError);
      final theirs = game.collection.firstWhere(game.portraysChallenger);
      expect(game.availableFighters, isNot(contains(theirs)));
      await expectLater(game.submitFighters([theirs]), throwsArgumentError);
      expect(game.yourFight, isNull);
      await game.submitFighters(oneEach(game.availableFighters));

      // Friends' and chance's teams too, over a few weeks.
      for (var day = LoopStep.fight; day < 22; day++) {
        await game.advanceDay();
        for (final fight in await game.fightsOn(game.day - 1)) {
          final subjects = [for (final f in fight.fighters) f.card.subject];
          expect(subjects.toSet(), hasLength(subjects.length), reason: 'day ${fight.day}');
          expect(subjects, isNot(contains(fight.challenger.subject)), reason: 'day ${fight.day}');
        }
      }
    },
  );

  test("today's description is one of the theme's hints", () async {
    // A Monday: prompts are written for Thursday's snow on day 1.
    final game = await launchedGame(launchDate: firstMonday);
    expect(game.promptTheme, DailyTheme.snow);
    final snow = [for (final e in await game.contentEntries(HintPool.snow)) e.text];
    expect(snow, contains(game.promptHint));
  });

  test('the content screen works on the mockup, from the next day on', () async {
    // A Monday: prompts are written for Thursday's snow on days 1 and 8.
    final game = await launchedGame(launchDate: DateTime.utc(2026, 10, 5, 12));
    expect(game.canEditContent, isTrue);
    expect(game.promptTheme, DailyTheme.snow);
    final hint = game.promptHint;
    for (final entry in await game.contentEntries(HintPool.snow)) {
      await game.retireContent(entry);
    }
    final hints = await game.addContent(HintPool.snow, const [
      HintDraft(text: ' a chili lover ', premadeTitle: ' The Chili King '),
      HintDraft(text: 'A Chili Lover', premadeTitle: 'Another'),
    ]);
    expect(
      (hints.added.single.text, hints.added.single.premadeTitle),
      ('a chili lover', 'The Chili King'),
    );
    expect(hints.skipped, ['A Chili Lover']);
    await expectLater(
      game.addContent(HintPool.snow, [HintDraft(text: 'long', premadeTitle: 'x' * 61)]),
      throwsArgumentError,
    );
    expect((await game.contentEntries(HintPool.snow)).map((e) => e.text), ['a chili lover']);
    expect(game.promptHint, hint, reason: "today's picks stay");

    for (var day = 2; day <= 9; day++) {
      await game.advanceDay();
      if (day == 8) expect(game.promptHint, 'a chili lover');
    }
  });

  test('the theme follows the weekday, with a hint for it', () async {
    // A Friday: the misty jungle, then space on Saturday and the castle on Sunday.
    final game = await launchedGame(launchDate: DateTime.utc(2026, 10, 9, 12));
    expect(game.theme, DailyTheme.jungle);
    expect(
      game.promptTheme,
      DailyTheme.forest,
      reason: "Monday's, when today's challengers are fought",
    );
    expect(game.promptHint, isNotNull);
    final themes = <DailyTheme>[];
    for (var i = 0; i < 3; i++) {
      await game.advanceDay();
      themes.add(game.theme);
    }
    expect(themes, [DailyTheme.space, DailyTheme.castle, DailyTheme.forest]);
  });

  test('pulls turn duplicates into upgrade points', () async {
    final game = await launchedGame();
    await expectLater(
      game.pull(1, banner: GachaBanner.weekly),
      throwsStateError,
      reason: 'opens with the finale',
    );
    final outcomes = await game.pull(10);
    expect(outcomes, hasLength(10));
    expect(
      outcomes.any((o) => o.card.rarity == Rarity.legend),
      isTrue,
      reason: 'the beginner guarantee',
    );
    expect(game.tickets, 0);
    await expectLater(game.pull(1), throwsStateError);

    while (!game.collection.any((o) => o.hasUnspentPoints)) {
      await game.advanceDay();
      if (game.promptToDraw != null) await game.submitChallenger(doodle);
      await game.pull(game.tickets);
    }
    final owned = game.collection.firstWhere((o) => o.hasUnspentPoints);
    await game.unlockNextUpgrade(owned);
    expect(owned.unlocked, [UpgradeEffect.shadow]);
  });

  test('the mockup allows every upgrade on credit', () async {
    final game = await launchedGame();
    final owned = game.collection.firstWhere((o) => o.card.rarity == Rarity.adventurer);
    expect(owned.upgradePoints, 0);
    while (owned.nextUpgrade != UpgradeEffect.element) {
      await game.unlockNextUpgrade(owned);
    }
    await expectLater(
      game.unlockNextUpgrade(owned),
      throwsArgumentError,
      reason: 'the element needs a choice',
    );
    await game.unlockNextUpgrade(owned, element: ElementKind.storm);
    while (owned.nextUpgrade != null) {
      await game.unlockNextUpgrade(owned);
    }
    expect(owned.unlocked, owned.path);
    expect(owned.upgradePoints, -29, reason: '1 + 1 + 2 + 3 + 5 + 7 + 10 duplicates on credit');
    expect(game.canUpgrade(owned), isFalse);
    expect(game.upgradesAvailable, 0);
  });

  test(
    'the feedback board starts with two of the friends\' suggestions, to upvote and add to',
    () async {
      final game = await launchedGame();
      final board = await game.suggestions();
      expect(board, hasLength(2));
      expect(board.first.votes, 1, reason: 'the upvoted one first');
      expect(board.every((s) => !s.yours && s.author != game.you.name), isTrue);

      final voted = await game.voteOn(board.last, up: true);
      expect((voted.votes, voted.voted), (1, true));
      final mine = await game.suggest(
        kind: SuggestionKind.bug,
        title: 'Oops',
        description: 'Something broke.',
      );
      expect((mine.yours, mine.author), (true, game.you.name));
      expect((await game.suggestions()).map((s) => s.title), contains('Oops'));
      await expectLater(game.voteOn(mine, up: true), throwsArgumentError, reason: 'not your own');
      // Like a server admin, you can remove any in the mockup.
      expect((await game.suggestions()).every((s) => s.removable), isTrue);
      await game.removeSuggestion(mine);
      expect((await game.suggestions()).map((s) => s.title), isNot(contains('Oops')));
    },
  );

  test(
    "a friend commented on their upvoted suggestion; you comment, and remove any like a server admin",
    () async {
      final game = await launchedGame();
      final board = await game.suggestions();
      expect(board.map((s) => s.comments), [1, 0]);
      final sample = (await game.suggestionComments(board.first)).single;
      expect((sample.yours, sample.removable), (false, true));

      final mine = await game.commentOn(board.last, ' Happens to me too. ');
      expect((mine.text, mine.author, mine.yours), ('Happens to me too.', game.you.name, true));
      await expectLater(game.commentOn(board.last, ' '), throwsArgumentError);
      expect((await game.suggestions()).map((s) => s.comments), [1, 1]);
      await game.removeComment(board.first, sample);
      expect(await game.suggestionComments(board.first), isEmpty);

      await game.setSuggestionStatus(board.last, SuggestionStatus.rejected);
      await expectLater(game.commentOn(board.last, 'Why?'), throwsStateError, reason: 'rejected');
      expect(await game.suggestionComments(board.last), hasLength(1), reason: 'they stay');
    },
  );

  test(
    'in the mockup you set statuses like a server admin, and confirm your own fixed for a pull',
    () async {
      final game = await launchedGame();
      final board = await game.suggestions();
      expect(board.map((s) => s.status), [SuggestionStatus.open, SuggestionStatus.inProgress]);
      final mine = await game.suggest(
        kind: SuggestionKind.bug,
        title: 'Oops',
        description: 'Something broke.',
      );
      expect(mine.confirmable, isFalse);
      await expectLater(game.confirmFixed(mine), throwsStateError, reason: 'not in review yet');
      await expectLater(game.setSuggestionStatus(mine, SuggestionStatus.done), throwsArgumentError);
      final inReview = await game.setSuggestionStatus(mine, SuggestionStatus.inReview);
      expect(inReview.confirmable, isTrue);
      final giftsBefore = game.gifts.length;
      final done = await game.confirmFixed(inReview);
      expect(done.status, SuggestionStatus.done);
      expect(game.gifts, hasLength(giftsBefore + 1));
      expect(
        (game.gifts.last.message, game.gifts.last.pulls),
        ('Oops has been fixed. Thank you for reporting it.', 1),
      );
      await expectLater(
        game.setSuggestionStatus(done, SuggestionStatus.open),
        throwsStateError,
        reason: 'done stays done',
      );
    },
  );

  test('your challenger that won its fight has its stars for you to collect, once', () async {
    // Day 2's challenger is fought on day 4; the mockup's challengers of day 2 win.
    final game = await launchedGame(day: 2);
    await game.submitChallenger(doodle);
    await game.advanceDay();
    await game.advanceDay();
    expect(
      game.challengers.firstWhere((r) => r.card.day == 2).starsToCollect,
      0,
      reason: 'fought today',
    );
    await game.advanceDay();
    final record = game.challengers.firstWhere((r) => r.card.day == 2);
    expect(record.wins, 1);
    expect(record.starsToCollect, greaterThanOrEqualTo(Stars.challengerBase));
    expect(game.challengersToCollect, 1);
    final before = game.stars;
    await game.collectChallengerStars(record);
    expect(game.stars, before + record.starsToCollect);
    final collected = game.challengers.firstWhere((r) => r.card.day == 2);
    expect((collected.starsToCollect, collected.starsCollected), (0, record.starsToCollect));
    await game.collectChallengerStars(record);
    expect(game.stars, before + record.starsToCollect, reason: 'once');
  });

  test('a pull tops up the pulls it is short of with ten stars each', () async {
    final game = await launchedGame(day: 2);
    await game.submitPrompt('Sunburnt', game.promptCandidates.first);
    await game.submitChallenger(doodle);
    await game.advanceDay();
    await game.submitPrompt('Sunburnt', game.promptCandidates.first);
    await game.submitChallenger(doodle);
    expect(game.stars, 4 * 3);
    while (game.tickets > 1) {
      await game.pull(min(game.tickets - 1, 10));
    }
    expect((game.pullsToBuy(1), game.pullsToBuy(2), game.pullsToBuy(10)), (0, 1, 9));
    expect((game.canAffordPull(2), game.canAffordPull(3)), (true, false));
    await expectLater(game.pull(2), throwsStateError, reason: 'only when asked');
    await expectLater(game.pull(3, topUp: true), throwsStateError, reason: 'too few stars');
    expect((game.tickets, game.stars), (1, 12));
    final outcomes = await game.pull(2, topUp: true);
    expect(outcomes, hasLength(2));
    expect((game.tickets, game.stars), (0, 2));
  });

  test('a hurry is free and can be sent once per day', () async {
    final game = await launchedGame();
    final tickets = game.tickets;
    expect(await game.sendHurry(game.otherPlayers.first), isTrue);
    expect(await game.sendHurry(game.otherPlayers.last), isFalse);
    expect(game.tickets, tickets);
    expect(game.hurrySentTo, game.otherPlayers.first);
    expect(game.hurryMessage, isNull, reason: 'none added');
    await game.advanceDay();
    expect(game.hurrySentTo, isNull);
    expect(game.day, 2);
    expect(await game.sendHurry(game.otherPlayers.first, message: '  Tick tock ⏰  '), isTrue);
    expect(game.hurryMessage, 'Tick tock ⏰');
    await game.advanceDay();
    expect(game.hurryMessage, isNull, reason: 'a new day');
  });

  test(
    'once a week is over, its challengers are ranked and the 1st joins the pool as a hero',
    () async {
      // A Monday: day 7 is the Sunday the week ends on.
      final game = await launchedGame(launchDate: DateTime.utc(2026, 10, 5, 12));
      for (var day = 1; day <= 7; day++) {
        expect(game.weeklyHeroes, isEmpty);
        expect(await game.weekRanking(), isNull);
        await game.advanceDay();
      }
      final ranking = (await game.weekRanking())!;
      expect(ranking.day, 7);
      final ranked = ranking.challengers;
      expect(ranked, isNotEmpty);
      // The ones fought that week: drawn on days 2 to 5 (nobody draws on day
      // 1); day 6's are fought on Monday, next week.
      expect(ranked.map((r) => r.card.day).toSet(), {2, 3, 4, 5});
      expect([
        for (final r in ranked) r.stars,
      ], [...ranked.map((r) => r.stars)]..sort((a, b) => b.compareTo(a)));
      // Ranked like online: ties go to artists not ranked yet, then by the
      // artist's boost stars, the win rate and the latest day.
      expect(Finale.order([for (final r in ranked) r.rankedBy]), [
        for (var i = 0; i < ranked.length; i++) i,
      ]);
      expect([for (final r in ranked) r.place], [for (var i = 1; i <= ranked.length; i++) i]);
      for (final r in ranked) {
        expect(
          r.artistBoostStars,
          ranked
              .where((o) => o.card.artist == r.card.artist)
              .fold(0, (sum, o) => sum + o.boostStars),
        );
      }
      expect(
        ranked.first.stars,
        greaterThan(Stars.challengerBase),
        reason: 'everyone spreads their stars',
      );

      // The 1st place is crowned, a hero.
      final heroes = game.weeklyHeroes;
      expect(
        [for (final h in heroes) (h.card.id, h.day, h.stars, h.place, h.card.rarity)],
        [(ranked[0].card.id, 7, 11, 1, Rarity.hero)],
      );
      expect(
        [for (final r in ranking.heroes) (r.card.id, r.heroRarity)],
        [(ranked[0].card.id, Rarity.hero)],
      );
      expect(ranked.skip(1).every((r) => !r.isWeeklyHero), isTrue);
      final pool = {for (final c in game.pool) c.id: c.rarity};
      expect(pool[ranked[0].card.id], Rarity.hero, reason: 'pulled as a hero');
      expect(pool.keys, isNot(contains(ranked[1].card.id)), reason: 'the 2nd stays out');
      // Rate-up: the hero and the setup legend of the player it portrays.
      expect(game.rateUp, {
        ranked[0].card.id,
        for (final c in game.pool)
          if (c.rarity == Rarity.legend && c.subject == ranked[0].card.subject) c.id,
      });
      expect(game.rateUp, hasLength(2), reason: "the hero and its player's setup legend");
      expect(pool.keys, isNot(contains(ranked.last.card.id)));
    },
  );

  test("from the third week, the first Arena's win rates give extra stars", () async {
    // A Monday: days 1 to 7 are the first week, the Arena of its
    // challengers is voted on during days 8 to 14.
    final game = await launchedGame(launchDate: firstMonday);
    expect((await game.winRates())!.rates, isEmpty, reason: 'none in the first week');
    while (game.day < 8) {
      await game.advanceDay();
    }
    expect((await game.winRates())!.rates, isEmpty, reason: 'nor in the second');
    while (game.day < 15) {
      await game.advanceDay();
    }
    final rates = (await game.winRates())!;
    expect((rates.fromDay, rates.toDay), (8, 14));
    expect(rates.rates.where((r) => r.extraStars > 0), isNotEmpty);
    expect(
      rates.rates.where((r) => r.player.isYou || r.against.isYou),
      isNotEmpty,
      reason: 'you are in it',
    );

    // Your fight gets them, each side against the other's player.
    final against = game.fightChallenger!.subject;
    await game.submitFighters(oneEach(game.availableFighters));
    final fight = game.yourFight!;
    expect(
      [for (final f in fight.fighters) f.extraStars],
      [for (final f in fight.fighters) rates.extraStars(f.card.subject, against)],
    );
    expect(
      fight.challengerExtraStars,
      fight.fighters.fold(0, (sum, f) => sum + rates.extraStars(against, f.card.subject)),
    );
  });

  test(
    'three to boost every day from day 3, and one to fight from day 4, never one you boosted',
    () async {
      final game = await launchedGame();
      var boosted = <String>{};
      for (var day = 1; day < 9; day++) {
        expect(game.boostForfeited, isFalse, reason: 'day $day: you drew yesterday');
        expect(
          game.boostTargets,
          hasLength(day >= LoopStep.boost ? Boost.challengers : 0),
          reason: 'day $day',
        );
        expect(game.fightChallenger == null, day < LoopStep.fight, reason: 'day $day');
        if (game.fightChallenger case final challenger?) {
          expect(challenger.artist, isNot(game.you.name));
          expect(boosted, isNot(contains(challenger.id)), reason: 'day $day: not one you boosted');
        }
        boosted = {for (final t in game.boostTargets) t.challenger.id};
        if (game.promptToDraw != null) await game.submitChallenger(doodle);
        await game.advanceDay();
      }
    },
  );

  test(
    'the heroes won about two in three of the first week up to Saturday, so the second keeps its boost stars from Sunday',
    () async {
      final game = await launchedGame(launchDate: firstMonday, day: 6);
      expect(
        (game.boostBalance, game.boostNextWeek, game.boostStars),
        (null, false, 3),
        reason: "Saturday's: this week's",
      );
      await game.advanceDay();
      final balance = game.boostBalance!;
      expect(game.boostNextWeek, isTrue, reason: "Sunday's challengers are fought on Monday");
      expect((balance.fromDay, balance.toDay), (1, 6));
      expect(balance.heroPercent, greaterThanOrEqualTo(50));
      expect(balance.heroPercent, lessThan(70));
      expect((balance.previousStars, balance.change, balance.stars), (3, 0, 3));
      expect(game.boostStars, 3);
      if (game.boostTargets.isNotEmpty) expect(game.boostStarsLeft, 3);
      final sunday = (await game.playerStats(StatPeriod.week))!;
      expect(
        (sunday.boostBalance?.stars, sunday.boostNextWeek),
        (3, true),
        reason: "the week ranking shows next week's on Sunday",
      );

      await game.advanceDay();
      expect(game.boostNextWeek, isFalse);
      expect(game.boostStars, 3);
      final monday = (await game.playerStats(StatPeriod.week))!;
      expect(
        (monday.boostBalance!.stars, monday.boostNextWeek),
        (3, false),
        reason: 'the week ranking shows it',
      );
    },
  );

  test('skipping the drawing costs the next day\'s boosts', () async {
    final game = await launchedGame(day: 2);
    await game.advanceDay();
    expect(game.boostForfeited, isTrue);
    expect(game.boostTargets, isEmpty);
    expect(game.canBoost, isFalse);
    expect(() => game.setBoosts({}), throwsStateError);
    // Drawing today brings them back tomorrow.
    await game.submitChallenger(doodle);
    await game.advanceDay();
    expect(game.boostForfeited, isFalse);
    expect(game.boostTargets, hasLength(Boost.challengers));
  });

  test('the Addict streak starts over every 4 weeks, the longest stays', () async {
    // Day 1 is a Monday: the first round is days 1 to 28.
    final game = await launchedGame(launchDate: firstMonday, day: 9);
    expect(
      (game.addictStreak!.current, game.addictStreak!.longest, game.addictStreak!.startsOverOn),
      (9, 9, firstMonday.add(const Duration(days: 28))),
    );
    while (game.day < 30) {
      await game.advanceDay();
    }
    final streak = game.addictStreak!;
    expect(
      (streak.current, streak.longest),
      (2, 28),
      reason: 'days 29 and 30; all of the first round',
    );
    expect(streak.startsOverOn.weekday, DateTime.monday);
    final week = (await game.playerStats(StatPeriod.week))!;
    final addict = week.stats.firstWhere((s) => s.kind == PlayerStatKind.busyStreak);
    expect(addict.players.firstWhere((p) => p.player.isYou).value, 2);
    expect(addict.players.every((p) => p.value! <= 2), isTrue);
  });

  test('speed mode has no Addict streak', () async {
    final game = await launchedGame(speed: true);
    expect(game.addictStreak, isNull);
  });

  test('the Addict round starts on the Monday every 4 weeks, day 1 for the first', () {
    // Launched on a Wednesday: the launch week starts on day -1.
    int start(int day) =>
        addictRoundStart(day, weekStart: day - (day + 1) % 7, launchWeekStart: -1);
    expect(
      [
        for (final day in [1, 26, 27, 54, 55]) start(day),
      ],
      [1, 1, 27, 27, 55],
    );
  });
}
