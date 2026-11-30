import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/screens/win_rates_screen.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';

import '../helpers.dart';

void main() {
  testWidgets("every player opens their matchups that change stars", (tester) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await launchedGame(launchDate: firstMonday, day: 15);
    final rates = (await controller.winRates())!;

    await tester.pumpWidget(MaterialApp(home: WinRatesScreen(controller: controller)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(
      find.textContaining('From the Arena votes of days 8 to 14, on the challengers of days 1 to 7.'),
      findsOneWidget,
    );
    expect(
      find.textContaining("Clearly win the Arena matchups against a player's portraits for +1 ★ against them"),
      findsOneWidget,
    );
    // How it works, folded.
    final howItWorks = howWinRatesWork();
    expect(howItWorks, contains("Each player's first 3 votes on a pair of players count"));
    expect(howItWorks, contains('from at least 3 players'));
    expect(howItWorks, contains('4 of 4, 6 of 7, 8 of 10, 11 of 15, 14 of 20'), reason: 'the wins needed');
    expect(find.text(howItWorks), findsNothing);
    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    expect(find.text(howItWorks), findsOneWidget);

    // Every player is a card with their basic drawing as the preview.
    final players = controller.server.players;
    expect(find.widgetWithText(FilledButton, 'Win rates'), findsNWidgets(players.length));
    for (final player in players) {
      expect(basicDrawingOf(controller, player), isNotNull, reason: player.name);
    }
    expect(find.byType(SketchView), findsNWidgets(players.length));

    // A player with extra stars: their matchups, theirs on the left.
    final best = rates.rates.firstWhere((r) => r.extraStars > 0 && r.matchups > 4);
    final index = players.indexWhere((p) => p.name == best.player.name);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Win rates').at(index));
    await tester.tap(find.widgetWithText(FilledButton, 'Win rates').at(index));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.byType(PlayerWinRatesScreen), findsOneWidget);
    expect(find.text('+${best.extraStars} ★'), findsWidgets);
    expect(find.text('won ${best.wins} of ${best.matchups}'), findsWidgets);
    expect(find.text('${best.winsNeeded} needed'), findsWidgets);
    expect(find.text('${best.matchups} matchups from ${best.voters} voters'), findsWidgets);
    expect(find.text('vs'), findsWidgets);

    // Only the matchups that change stars on either side.
    final changing = {
      for (final r in rates.rates)
        if (r.extraStars > 0 && (r.player.name == best.player.name || r.against.name == best.player.name))
          r.player.name == best.player.name ? r.against.name : r.player.name,
    };
    expect(find.text('vs'), findsNWidgets(changing.length));
    // The two sides of a matchup are the same size, extra stars or not.
    for (final vs in find.text('vs').evaluate()) {
      final row = find.ancestor(of: find.byWidget(vs.widget), matching: find.byType(Row)).first;
      final sides = find.descendant(of: row, matching: find.byType(Card));
      expect(tester.getSize(sides.at(0)), tester.getSize(sides.at(1)));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the matchups that came close are folded', (tester) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await launchedGame(launchDate: firstMonday, day: 15);
    final rates = (await controller.winRates())!;
    // A win rate that's a few wins short, and one with too few voters.
    final short = rates.rates.firstWhere((r) => r.close && r.wins < r.winsNeeded!);
    final fewVoters = rates.rates.firstWhere((r) => r.close && r.wins >= r.winsNeeded!);
    expect(fewVoters.voters, lessThan(WinRates.minVoters));

    for (final (rate, line) in [
      (short, '${short.winsNeeded} needed · ${short.winsNeeded! - short.wins} short'),
      (fewVoters, '${fewVoters.winsNeeded} needed · ${WinRates.minVoters} voters needed'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerWinRatesScreen(controller: controller, player: rate.player, rates: rates),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(line), findsNothing, reason: 'folded');
      await tester.tap(find.textContaining('Close ('));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      expect(find.text(line), findsOneWidget);
      expect(find.text('won ${rate.wins} of ${rate.matchups}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a player without star changes has no matchups', (tester) async {
    final controller = await launchedGame(launchDate: firstMonday);
    final rates = (await controller.winRates())!;
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerWinRatesScreen(controller: controller, player: controller.server.players.first, rates: rates),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No extra stars for or against'), findsOneWidget);
    expect(find.textContaining('Close ('), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
