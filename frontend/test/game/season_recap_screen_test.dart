import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/screens/season_recap_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/hub_tile.dart';

import '../helpers.dart';

void main() {
  test("season 1's recap opens on season 2's first day, for good", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 49);
    expect(game.recapSeasons, isEmpty);
    expect(game.seasonStart(2), 50);
    expect(game.seasonStart(1), 1);
    expect(Unavailable.seasonRecap(game), contains("Season 1's recap opens when season 2 starts"));
    await expectLater(game.seasonRecap(1), throwsStateError);
    await game.advanceDay();
    expect(game.day, 50);
    expect(game.recapSeasons, [1]);
    expect(Unavailable.seasonRecap(game), isNull);

    final recap = await game.seasonRecap(1);
    expect([for (final w in recap.weeks) w.week], [0, 1, 2, 3, 4, 5, 6]);
    expect([for (final w in recap.weeks) w.day], [7, 14, 21, 28, 35, 42, 49]);
    // Arenas are decided and worlds open the Monday after a week of votes:
    // week 5's today, week 6's next Monday.
    expect([for (final w in recap.weeks) w.world != null], [...List.filled(6, true), false]);
    expect(recap.weeks.last.arena, isEmpty);
    expect(recap.weeks[1].heroes, isNotEmpty);
    expect(recap.weeks[1].arena.map((c) => c.place), [1, 2, 3]);
    expect(recap.weeks[1].bosses.every((b) => b.stage != null && b.stars != null), isTrue);
    expect(recap.players, hasLength(game.server.players.length));
    for (final stat in PlayerStatKind.values) {
      expect(recap.championsOf(stat), isNotEmpty, reason: stat.label);
    }
    expect(recap.mostBoosted, isNotNull);
    expect(recap.mostWins, isNotNull);
  });

  test('speed mode has no recap', () async {
    final game = await launchedGame(speed: true);
    expect(game.recapSeasons, isEmpty);
    expect(Unavailable.seasonRecap(game), 'Speed mode has no seasons.');
  });

  testWidgets('the recap shows its weeks, champions and highlights, each drawing opening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 50);
    await game.markTutorialSeen(Tutorial.seasonRecap.key);

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season recap');
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.text('Season 1 recap'), findsOneWidget);
    final page = find.byType(Scrollable).first;
    expect(find.text('Season 1 is over'), findsOneWidget);
    expect(find.text('Most boosted'), findsOneWidget);
    expect(find.text('Most wins'), findsOneWidget);
    for (final stat in PlayerStatKind.values) {
      expect(find.text(stat.label, skipOffstage: false), findsOneWidget);
    }

    // A champion's stat opens every player's total and trophies.
    await tester.scrollUntilVisible(
      find.text(PlayerStatKind.mostWins.label),
      200,
      scrollable: page,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(PlayerStatKind.mostWins.label));
    await tester.pumpAndSettle();
    expect(find.textContaining('wins'), findsWidgets);
    expect(find.textContaining(' (you)'), findsOneWidget);

    // Week by week, the last one still waiting for its Arena and world.
    await tester.scrollUntilVisible(find.text('Week 6'), 300, scrollable: page);
    await tester.pumpAndSettle();
    expect(find.textContaining('Its Arena winners and bosses come on'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Week 0'), -300, scrollable: page);
    await tester.pumpAndSettle();
    final hero = find.bySemanticsLabel(RegExp('^Weekly hero: ')).first;
    await tester.tap(hero);
    await tester.pumpAndSettle();
    expect(find.byType(RecapCardScreen), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Weekly hero · \d+ ★$')), findsOneWidget);
    expect(find.text('Drawn by'), findsOneWidget);
    expect(find.text('Prompt by', skipOffstage: false), findsOneWidget, reason: 'a challenger');
  });

  testWidgets("before season 2, the heroes menu's recap says when it opens", (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season recap');
    await tester.ensureVisible(tile);
    expect(tester.widget<HubTile>(tile).onTap, isNull);
    expect(tester.widget<HubTile>(tile).unavailable, contains('season 2 starts'));
  });
}
