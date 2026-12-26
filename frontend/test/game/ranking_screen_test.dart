import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/screens/fight_history_screen.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/player_stats_view.dart';
import 'package:frontend/game/screens/player_week_view.dart';
import 'package:frontend/game/screens/ranking_detail_screen.dart';
import 'package:frontend/game/screens/ranking_screen.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  test('weeks are numbered from the launch week, Monday to Sunday', () async {
    // Launched on a Wednesday: week 0 is days 1 to 5, week 1 starts on Monday, day 6.
    final game = await launchedGame(launchDate: firstMonday.add(const Duration(days: 2)));
    for (final day in [1, 1, 2, 3, 6, 9]) {
      while (game.day < day) {
        await game.advanceDay();
      }
      expect(
        [
          for (final d in [1, 5, 6, 12, 13]) game.weekOf(d),
        ],
        [0, 0, 1, 1, 2],
        reason: 'on day $day',
      );
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('a full roster of ten has ten colors in the challenger pie ($brightness)', (
      tester,
    ) async {
      final weeks = [for (var i = 0; i < 10; i++) PlayerWeek(name: 'P$i', position: i, chosen: 1)];
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: SingleChildScrollView(child: PlayersDashboard(weeks: weeks)),
          ),
        ),
      );
      final dots = [
        for (final box in tester.widgetList<Container>(find.byType(Container)))
          if (box.decoration case BoxDecoration(shape: BoxShape.circle, :final color?)) color,
      ];
      expect(dots, hasLength(10));
      expect(dots.toSet(), hasLength(10), reason: 'every player has a color of their own');
      final grey = ThemeData(brightness: brightness).colorScheme.outline;
      expect(dots, isNot(contains(grey)));
    });
  }

  test('tied players share a place, the next one skips theirs', () {
    final [a, b, c, d] = const [
      Player(id: 'a', name: 'A'),
      Player(id: 'b', name: 'B'),
      Player(id: 'c', name: 'C'),
      Player(id: 'd', name: 'D'),
    ];
    final stat = PlayerStat.rank(PlayerStatKind.mostWins, [
      (a, 1, 0),
      (b, 3, 1),
      (c, 1, 0),
      (d, 3, 0),
    ]);
    expect(
      [for (final p in stat.players) (p.player.name, p.value, p.place, p.first)],
      [('B', 3, 1, true), ('D', 3, 1, true), ('A', 1, 3, false), ('C', 1, 3, false)],
    );
    final none = PlayerStat.rank(PlayerStatKind.busyStreak, [(a, 0, 0), (b, 0, 0)]);
    expect(none.players.where((p) => p.first), isEmpty, reason: 'a first place of 0 wins nothing');
  });

  testWidgets(
    "this week: the players ranked, boosts kept secret, and only who the challengers portray",
    (tester) async {
      _phone(tester);
      final controller = await launchedGame(launchDate: firstMonday);
      for (var day = 1; day < 4; day++) {
        await controller.advanceDay();
      }

      await tester.pumpWidget(MaterialApp(home: RankingScreen(controller: controller)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      // The players' view of this week first.
      expect(find.byType(PlayerStatsView), findsOneWidget);
      expect(find.textContaining('Week 0, so far.'), findsOneWidget);
      expect(find.textContaining('wins a trophy worth 3 ★'), findsOneWidget);
      final week = (await controller.playerStats(StatPeriod.week))!;
      final wins = week.stats.firstWhere((s) => s.kind == PlayerStatKind.mostWins);
      expect(find.text(PlayerStatKind.mostWins.description), findsOneWidget);
      for (final placed in wins.players) {
        expect(
          find.text(placed.player.isYou ? '${placed.player.name} (you)' : placed.player.name),
          findsOneWidget,
        );
      }
      expect(find.text('${wins.players.first.value} wins'), findsWidgets);
      final firsts = find.byKey(const ValueKey('first-place'));
      expect(firsts, findsNWidgets(wins.players.where((p) => p.first).length));
      expect(
        tester.widgetList<Icon>(firsts).map((i) => i.icon),
        everyElement(Icons.emoji_events_outlined),
        reason: 'not won yet',
      );

      // Boosts are secret this week.
      await tester.tap(find.text('Grand Artist'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Secret until the week is over'), findsOneWidget);
      expect(
        find.textContaining(' ★'),
        findsOneWidget,
        reason: 'only in the trophy line, no values',
      );
      await tester.tap(find.text('Addict'));
      await tester.pumpAndSettle();
      expect(find.text(PlayerStatKind.busyStreak.description), findsOneWidget);
      // The chips wrap onto more lines on a phone: every one is on screen.
      for (final kind in PlayerStatKind.values) {
        final chip = tester.getRect(find.widgetWithText(ChoiceChip, kind.label));
        expect(chip.left >= 0 && chip.right <= 400, isTrue, reason: '${kind.label} fits the width');
      }
      expect(
        find
            .byType(Scrollable)
            .evaluate()
            .where((e) => (e.widget as Scrollable).axis == Axis.horizontal),
        isEmpty,
      );
      await tester.tap(find.text('Hurry Crew'));
      await tester.pumpAndSettle();
      expect(find.text(PlayerStatKind.mostHurried.description), findsOneWidget);
      final hurried = week.stats.firstWhere((s) => s.kind == PlayerStatKind.mostHurried);
      expect(find.text('${hurried.players.first.value} hurries'), findsWidgets);
      expect(find.textContaining('Hurries count once they hit'), findsOneWidget);
      await tester.tap(find.text('Prompt Engineer'));
      await tester.pumpAndSettle();
      expect(find.text(PlayerStatKind.mostPrompted.description), findsOneWidget);
      expect(
        find.textContaining('Secret until the week is over'),
        findsOneWidget,
        reason: 'like Grand Artist',
      );

      // The challengers of this week: only who they portray.
      await tester.tap(find.text('Challengers'));
      await tester.pumpAndSettle();
      expect(find.byType(PlayersDashboard), findsOneWidget);
      final total = week.portrayed.fold(0, (sum, p) => sum + p.$2);
      expect(total, greaterThan(0));
      expect(
        find.textContaining('Week 0, so far: $total challengers drawn for this week'),
        findsOneWidget,
      );
      expect(find.textContaining('#1'), findsNothing, reason: 'no ranking before the week is over');
      expect(find.byType(CardboardCard), findsNothing, reason: 'nor their drawings');
      expect(find.text('Boost balance'), findsNothing, reason: 'the first week has the base stars');

      // No last week yet, in either view.
      await tester.tap(find.text('Last week'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No ranking yet'), findsOneWidget);
      await tester.tap(find.text('Players'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No ranking yet'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets("this week's challengers: the boost stars they're boosted with, and why", (
    tester,
  ) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday, day: 8);
    final balance = (await controller.playerStats(StatPeriod.week))!.boostBalance!;
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: controller, view: RankingView.challengers),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    // The rules behind it are in the boost tutorial.
    expect(find.text('Boost balance'), findsOneWidget);
    expect(find.text('${balance.stars} ★ a day'), findsOneWidget);
    expect(
      find.text('Same as last week (hero win rate ${balance.heroPercent}%)'),
      findsOneWidget,
      reason: "the mockup's heroes won about two fights in three: between 50% and 70%",
    );
    expect(
      find.text("Next week's boost balance"),
      findsNothing,
      reason: "on Monday it's this week's",
    );
  });

  testWidgets(
    "on Sunday, this week's challengers show next week's boost stars, as that day's boosts give them",
    (tester) async {
      _phone(tester);
      final controller = await launchedGame(launchDate: firstMonday, day: 14);
      final week = (await controller.playerStats(StatPeriod.week))!;
      final balance = week.boostBalance!;
      expect(week.boostNextWeek, isTrue);
      expect(balance.stars, controller.boostStars, reason: 'the stars of the boost step');
      expect(balance.fromDay, 8, reason: "from this week's fights");
      await tester.pumpWidget(
        MaterialApp(
          home: RankingScreen(controller: controller, view: RankingView.challengers),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      expect(find.text("Next week's boost balance"), findsOneWidget);
      expect(find.text('Boost balance'), findsNothing);
      expect(find.text('${balance.stars} ★ a day'), findsOneWidget);
      expect(
        find.text('Same as this week (hero win rate ${balance.heroPercent}%)'),
        findsOneWidget,
      );
    },
  );

  testWidgets("server admins reveal this week's secrets: stats, challengers and the open Arena", (
    tester,
  ) async {
    _phone(tester);
    // Day 10: week 1, with week 0's challengers in the Arena.
    final controller = await launchedGame(launchDate: firstMonday, day: 10);
    expect(controller.canManageServers, isTrue, reason: 'like a server admin in the mockup');
    await tester.pumpWidget(MaterialApp(home: RankingScreen(controller: controller)));
    await tester.pumpAndSettle();
    final reveal = find.widgetWithText(FilterChip, 'Reveal secrets (admin)');
    expect(reveal, findsOneWidget);

    await tester.tap(find.text('Grand Artist'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Secret until the week is over'), findsOneWidget);
    await tester.tap(reveal);
    await tester.pumpAndSettle();
    expect(find.textContaining('Secret until the week is over'), findsNothing, reason: 'revealed');
    final week = (await controller.playerStats(StatPeriod.week, reveal: true))!;
    final boosted = week.stats.firstWhere((s) => s.kind == PlayerStatKind.mostBoosted);
    expect(boosted.secret, isFalse);
    expect(boosted.players.every((p) => p.value != null), isTrue);

    await tester.tap(find.text('Challengers'));
    await tester.pumpAndSettle();
    final ranking = (await controller.weekRanking(reveal: true))!;
    expect(ranking.challengers, isNotEmpty);
    expect(
      find.textContaining('Revealed: week 1 so far, ${ranking.challengers.length} challengers'),
      findsOneWidget,
    );
    expect(find.textContaining('Weekly hero'), findsNothing, reason: 'none crowned yet');
    expect(find.text('${ranking.challengers.first.stars} ★'), findsWidgets);

    await tester.tap(find.text('Arena'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining("Revealed: the Arena of week 0's challengers so far"),
      findsOneWidget,
    );
    expect(find.textContaining('Arena winner'), findsNothing, reason: 'not decided yet');
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    // Last week has no secrets: no chip there.
    await tester.tap(find.text('Last week'));
    await tester.pumpAndSettle();
    expect(reveal, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("last week: the players' trophies", (tester) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < 8; day++) {
      await controller.advanceDay();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: controller, period: StatPeriod.lastWeek),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Week 0. The first place of each category won a trophy worth 3 ★.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Grand Artist'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Secret'), findsNothing, reason: 'not once the week is over');
    final last = (await controller.playerStats(StatPeriod.lastWeek))!;
    final boosted = last.stats.firstWhere((s) => s.kind == PlayerStatKind.mostBoosted);
    final firsts = boosted.players.where((p) => p.first);
    expect(find.textContaining('+3'), findsNothing, reason: 'no stars in the table');
    final first = find.byKey(const ValueKey('first-place'));
    expect(first, findsNWidgets(firsts.length));
    expect(
      tester.widgetList<Icon>(first).map((i) => i.icon),
      everyElement(Icons.emoji_events_rounded),
      reason: 'won',
    );
    for (final place in [for (final p in boosted.players) '${p.place}']) {
      expect(find.text(place), findsNothing, reason: 'no place numbers');
    }
    final withTrophies = boosted.players.where((p) => p.trophies > 0);
    expect(find.textContaining('×'), findsNWidgets(withTrophies.length));
    for (final placed in withTrophies) {
      expect(find.text('×${placed.trophies}'), findsWidgets);
    }
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("last week's players: what each one's count is made of, yours first", (tester) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < 15; day++) {
      await controller.advanceDay();
    }
    final ranking = (await controller.weekRanking())!;
    final last = (await controller.playerStats(StatPeriod.lastWeek))!;
    final you = controller.you;
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: controller, period: StatPeriod.lastWeek),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    // Giant Slayer: yours first, every fight you had, marked won or lost, and
    // how many it counted.
    expect(find.text('Behind the ranking'), findsOneWidget);
    expect(
      find.text('${you.name} (you)'),
      findsWidgets,
      reason: 'in the leaderboard and the dropdown',
    );
    final yourWeek = (await controller.playerWeek(you))!;
    expect(
      find.byType(RankTile).evaluate().length + find.byType(WeeklyHeroCard).evaluate().length,
      yourWeek.fights.length,
    );
    expect(
      find.text('${yourWeek.countedFights.length} counted of ${yourWeek.fights.length}'),
      findsOneWidget,
    );
    expect(find.byType(FightResultMark).evaluate().length, yourWeek.fights.length);
    final marks = [
      for (final mark in tester.widgetList<FightResultMark>(find.byType(FightResultMark)))
        (
          tester
              .widget<Icon>(find.descendant(of: find.byWidget(mark), matching: find.byType(Icon)))
              .icon,
          tester
              .widget<Text>(find.descendant(of: find.byWidget(mark), matching: find.byType(Text)))
              .textSpan!
              .toPlainText(),
        ),
    ];
    expect(marks, [
      for (final f in yourWeek.fights)
        (
          f.fightersWin ? Icons.check_rounded : Icons.close_rounded,
          '${f.fightersWin ? 'Won' : 'Lost'}${f.byChance ? ' · By chance' : ''}',
        ),
    ]);

    // The dropdown lists the players in the leaderboard's order.
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    final wins = last.stats.firstWhere((s) => s.kind == PlayerStatKind.mostWins);
    final menu = [
      for (final item in tester.widgetList<DropdownMenuItem<String>>(
        find.byType(DropdownMenuItem<String>),
      ))
        item.value,
    ];
    // The open menu's items come last, after the button's own.
    expect(menu.sublist(menu.length - wins.players.length), [
      for (final p in wins.players) p.player.id,
    ]);

    // Picks the player with the most fights won, which stays in Grand Artist.
    final top = wins.players.firstWhere((p) => !p.player.isYou).player;
    await tester.tap(find.text(top.name).last);
    await tester.pumpAndSettle();
    final topWeek = (await controller.playerWeek(top))!;
    expect(topWeek.fights, isNotEmpty);
    expect(
      find.byType(RankTile).evaluate().length + find.byType(WeeklyHeroCard).evaluate().length,
      topWeek.fights.length,
    );
    final fightCard = find.byType(RankTile).evaluate().isNotEmpty
        ? find.byType(RankTile)
        : find.byType(WeeklyHeroCard);
    await tester.ensureVisible(fightCard.first);
    await tester.pumpAndSettle();
    await tester.tap(fightCard.first);
    await tester.pumpAndSettle();
    expect(find.byType(FightReplayScreen), findsOneWidget, reason: 'a fight replays');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Grand Artist'));

    await tester.pumpAndSettle();
    await tester.tap(find.text('Grand Artist'));
    await tester.pumpAndSettle();
    final drawn = ranking.challengers.where((c) => c.card.artist == top.name).toList();
    expect(drawn, isNotEmpty);
    expect(
      find.byType(RankTile).evaluate().length + find.byType(WeeklyHeroCard).evaluate().length,
      drawn.length,
    );
    for (final entry in drawn) {
      expect(find.text(entry.card.title), findsWidgets);
    }
    final boosted = last.stats.firstWhere((s) => s.kind == PlayerStatKind.mostBoosted);
    expect(
      drawn.fold(0, (sum, c) => sum + c.boostStars),
      boosted.players.firstWhere((p) => p.player.id == top.id).value,
      reason: 'the cards add up to the count',
    );
    final card = find.text(drawn.first.card.title).last;
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(RankingDetailScreen), findsOneWidget, reason: 'a drawing shows its details');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Prompt Engineer: the challengers drawn from their titles.
    await tester.ensureVisible(find.text('Prompt Engineer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prompt Engineer'));
    await tester.pumpAndSettle();
    final prompted = ranking.challengers.where(
      (c) => !c.defaultPrompt && c.promptAuthor?.id == top.id,
    );
    expect(
      find.byType(RankTile).evaluate().length + find.byType(WeeklyHeroCard).evaluate().length,
      prompted.length,
    );

    // Hurry Crew: who hurried them, by day, never a message.
    await tester.ensureVisible(find.text('Hurry Crew'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hurry Crew'));
    await tester.pumpAndSettle();
    expect(find.byType(Chip), findsNWidgets(topWeek.hurries.length));
    for (final hurry in topWeek.hurries) {
      expect(find.text(fightDate(hurry.date)), findsOneWidget);
    }

    // Addict has nothing behind it.
    await tester.ensureVisible(find.text('Addict'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Addict'));
    await tester.pumpAndSettle();
    expect(find.text('Behind the ranking'), findsNothing);
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("the refresh button asks last week's breakdowns again", (tester) async {
    _phone(tester);
    final controller =
        await launchedGame(
              launchDate: firstMonday,
              create: () => _CountingSession(seed: 1, launchDate: firstMonday),
            )
            as _CountingSession;
    for (var day = 1; day < 15; day++) {
      await controller.advanceDay();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: controller, period: StatPeriod.lastWeek),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.playerWeeks, [false], reason: 'yours, as kept on the device');

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(controller.playerWeeks, [false, true], reason: 'asked again');
    expect(find.text('Behind the ranking'), findsOneWidget);

    // Once refreshed, another player's is asked again too.
    final other = controller.server.players.firstWhere((p) => !p.isYou);
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(other.name).last);
    await tester.pumpAndSettle();
    expect(controller.playerWeeks, [false, true, true]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("a challenger outside the ranking shows without a place", (tester) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < 9; day++) {
      await controller.advanceDay();
    }
    final ranked = (await controller.weekRanking())!.challengers.last;
    final outside = RankedChallenger(
      card: ranked.card,
      stars: ranked.stars,
      fights: 0,
      wins: 0,
      place: null,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              RankTile(entry: ranked),
              RankTile(entry: outside),
            ],
          ),
        ),
      ),
    );
    final places = find.descendant(
      of: find.byType(RankTile),
      matching: find.text('${ranked.place}'),
    );
    expect(places, findsOneWidget, reason: 'the ranked one alone');
    expect(find.text('null'), findsNothing);

    await tester.tap(find.byType(RankTile).last);
    await tester.pumpAndSettle();
    expect(find.byType(RankingDetailScreen), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text(ranked.card.subject)),
      findsOneWidget,
      reason: 'its title without a place',
    );
    expect(find.textContaining('#null'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("this week's players show nothing behind the ranking: it's last week's alone", (
    tester,
  ) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < 9; day++) {
      await controller.advanceDay();
    }
    await tester.pumpWidget(MaterialApp(home: RankingScreen(controller: controller)));
    await tester.pumpAndSettle();
    expect(find.text('Behind the ranking'), findsNothing);
    expect(playerWeekKinds, isNot(contains(PlayerStatKind.busyStreak)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("last week's challengers: the heroes first, then the others, each with its details", (
    tester,
  ) async {
    _phone(tester);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < 8; day++) {
      await controller.advanceDay();
    }
    final ranking = (await controller.weekRanking())!;
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(
          controller: controller,
          view: RankingView.challengers,
          period: StatPeriod.lastWeek,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(
      find.textContaining('Week 0: ${ranking.challengers.length} challengers'),
      findsOneWidget,
    );
    final hero = ranking.challengers.first;
    expect(find.text(hero.card.title), findsWidgets, reason: 'in its nameplate');
    expect(find.text('${hero.stars} ★').first, findsOneWidget);
    expect(find.textContaining('The top one became the weekly hero, a ★★★.'), findsOneWidget);
    expect(
      find.text('#1 · Weekly hero · ★★★'),
      findsOneWidget,
      reason: 'the hero on a bigger card',
    );
    expect(
      find.textContaining('#2 · Weekly hero'),
      findsNothing,
      reason: 'only the 1st is crowned',
    );
    expect(
      find.text('${ranking.challengers[1].place}'),
      findsWidgets,
      reason: 'the others numbered below',
    );
    expect(
      find.textContaining('Drawn by'),
      findsNothing,
      reason: 'details are on their own screen',
    );

    expect(find.text('Boost balance'), findsNothing, reason: "it's in this week's overview");

    // How often each player was chosen as a challenger, as a pie and a legend.
    expect(find.byType(PlayersDashboard), findsOneWidget);
    final weeks = PlayerWeek.ofRanking(controller.server.players, ranking);
    expect(
      weeks,
      hasLength(controller.server.players.length),
      reason: 'every player in the legend',
    );
    expect(weeks.map((w) => w.chosen).fold(0, (a, b) => a + b), ranking.challengers.length);
    expect([
      for (final w in weeks) w.chosen,
    ], [...weeks.map((w) => w.chosen)]..sort((a, b) => b.compareTo(a)));
    expect(find.text('Chosen as challenger'), findsOneWidget);
    final top = weeks.first;
    expect(
      find.text('${top.chosen} · ${(100 * top.chosen / ranking.challengers.length).round()}%'),
      findsWidgets,
    );

    // The refresh button asks again, and keeps the ranking shown.
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(find.text('#1 · Weekly hero · ★★★'), findsOneWidget);

    // The details of the weekly hero.
    await tester.ensureVisible(find.text('#1 · Weekly hero · ★★★'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#1 · Weekly hero · ★★★'));
    await tester.pumpAndSettle();
    expect(find.byType(RankingDetailScreen), findsOneWidget);
    expect(find.text('Weekly hero (Hero) with ${hero.stars} ★'), findsOneWidget);
    expect(find.text('Drawn by'), findsOneWidget);
    expect(find.text(hero.card.artist), findsOneWidget);
    expect(find.text('Day ${hero.card.day}'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(
      find.text(hero.card.scenery.label),
      findsOneWidget,
      reason: 'the theme of its prompt, not of the day it was drawn',
    );
    expect(hero.card.theme, isNotNull);
    expect(
      controller.themeOfDay(hero.card.day),
      isNot(hero.card.theme),
      reason: "it's fought two days after it's drawn",
    );
    expect(find.text(controller.themeOfDay(hero.card.day).label), findsNothing);
    // What its place was decided by after its boost stars.
    expect(find.text("${hero.card.artist}'s challengers this week"), findsOneWidget);
    expect(find.text('+${hero.artistBoostStars} ★ boosted'), findsOneWidget);
    expect(find.text('${hero.winPercent}% · won ${hero.wins} of ${hero.fights}'), findsOneWidget);
    final author = hero.promptAuthor!;
    expect(
      find.text(hero.defaultPrompt ? '${author.name} (default)' : author.name),
      findsOneWidget,
    );
    expect(
      find.text(hero.boostStars == 0 ? 'not boosted' : '+${hero.boostStars} ★'),
      findsOneWidget,
    );
    for (final boost in hero.boosts) {
      expect(
        find.text('${boost.booster.name}: +${boost.stars} ★${boost.byChance ? ' (default)' : ''}'),
        findsOneWidget,
      );
    }
    final fight = hero.foughtBy.single;
    expect(
      find.text(
        "${fight.challengerWon ? 'Won' : 'Lost'} against ${fight.player.name}'s team of heroes",
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    // Its drawing, full screen.
    await tester.tap(find.byType(CardboardCard).first);
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenDrawing), findsOneWidget);
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pumpAndSettle();
    expect(find.byType(FullScreenDrawing), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}

/// A mockup that records each `playerWeek` call's `refresh`.
class _CountingSession extends MockGameSession {
  _CountingSession({super.seed, super.launchDate});

  final List<bool> playerWeeks = [];

  @override
  Future<PlayerWeekDetails?> playerWeek(Player player, {bool refresh = false}) {
    playerWeeks.add(refresh);
    return super.playerWeek(player, refresh: refresh);
  }
}
