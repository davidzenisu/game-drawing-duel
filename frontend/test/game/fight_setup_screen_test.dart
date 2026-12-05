import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/game/screens/fight_setup_screen.dart';
import 'package:frontend/game/widgets/rest_badge.dart';
import 'package:frontend/game/widgets/fight_stage.dart';

import '../helpers.dart';

void main() {
  testWidgets('picking fighters shows the stars their win rates add for you or the challenger', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await launchedGame(launchDate: firstMonday, numberedTitles: true);
    // Last week's Arena gives this week's win rates, from the third week
    // on; find a day whose challenger meets a player your characters have a
    // win rate against.
    late OwnedCard pick;
    late int change;
    for (var found = false; !found;) {
      await controller.advanceDay();
      expect(controller.day, lessThan(22), reason: 'a star change within the third week');
      final rates = (await controller.winRates())!;
      final against = controller.fightChallenger?.subject;
      if (against == null) continue;
      for (final owned in controller.availableFighters) {
        // One to find in the roster by its title.
        if (controller.collection.where((o) => o.card.title == owned.card.title).length != 1) continue;
        final subject = owned.card.subject;
        change = rates.extraStars(subject, against) - rates.extraStars(against, subject);
        if (change != 0) {
          pick = owned;
          found = true;
          break;
        }
      }
    }

    await tester.pumpWidget(MaterialApp(home: FightSetupScreen(controller: controller)));
    await tester.pumpAndSettle();
    expect(find.byType(StarChangeBadge), findsNothing, reason: 'nobody picked yet');
    await tester.tap(find.text('Roster'));
    await tester.pumpAndSettle();
    final card = find.text(pick.card.title);
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).last);
    final label = '${change > 0 ? '+' : '−'}${change.abs()} ★';
    expect(find.text(label), findsWidgets, reason: 'shown in the roster');
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // On the stage, and summed up below it.
    expect(find.descendant(of: find.byType(FightStage), matching: find.text(label)), findsOneWidget);
    expect(
      find.text(change > 0 ? 'Win rates: your fighters +$change ★' : 'Win rates: the challenger +${-change} ★'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('once a player is in your team, their other characters are greyed out', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await launchedGame(launchDate: firstMonday, numberedTitles: true);
    for (var day = 1; day < LoopStep.fight; day++) {
      await controller.advanceDay();
    }
    // Two of one player, each to find in the roster by its title.
    final bySubject = <String, List<OwnedCard>>{};
    for (final owned in controller.availableFighters) {
      if (controller.collection.where((o) => o.card.title == owned.card.title).length != 1) continue;
      bySubject.putIfAbsent(owned.card.subject, () => []).add(owned);
    }
    final [first, twin, ...] = bySubject.values.firstWhere((cards) => cards.length > 1);
    final subject = first.card.subject;
    final others = controller.availableFighters.where((o) => o.card.subject == subject).length - 1;

    await tester.pumpWidget(MaterialApp(home: FightSetupScreen(controller: controller)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roster'));
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).last;
    // Once picked, its title shows on the stage too.
    Finder inRoster(String text) =>
        find.descendant(of: find.byType(GridView), matching: find.text(text, skipOffstage: false));
    await tester.scrollUntilVisible(inRoster(first.card.title), 200, scrollable: scrollable);
    await tester.tap(inRoster(first.card.title));
    await tester.pumpAndSettle();
    expect(find.text('Your roster · 1/${FightSetup.maxFighters} picked'), findsOneWidget);

    // The twin can't be picked, and says why.
    final hint = find.text('$subject is already in your team', skipOffstage: false);
    expect(hint, findsNWidgets(others));
    expect(find.text(twin.card.title, skipOffstage: false), findsNothing);
    await tester.scrollUntilVisible(hint.first, 200, scrollable: scrollable);
    await tester.tap(hint.first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Your roster · 1/${FightSetup.maxFighters} picked'), findsOneWidget);

    // Freeing the slot makes them pickable again.
    await tester.scrollUntilVisible(inRoster(first.card.title), 200, scrollable: scrollable);
    await tester.tap(inRoster(first.card.title));
    await tester.pumpAndSettle();
    expect(find.text('$subject is already in your team', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('resting characters show the days until they are back, last in the roster', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = await launchedGame(launchDate: firstMonday);
    for (var day = 1; day < LoopStep.fight; day++) {
      await controller.advanceDay();
    }
    final legend = controller.collection.firstWhere((o) => o.card.rarity == Rarity.legend);
    final basic = controller.collection.firstWhere(
      (o) => o.card.rarity == Rarity.basic && o.card.subject != legend.card.subject,
    );
    await controller.submitFighters([legend, basic]);
    await controller.advanceDay();

    await tester.pumpWidget(MaterialApp(home: FightSetupScreen(controller: controller)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Roster'));
    await tester.pumpAndSettle();
    final badges = find.byType(RestBadge, skipOffstage: false);
    await tester.scrollUntilVisible(badges.last, 200, scrollable: find.byType(Scrollable).last);
    expect(
      [for (final badge in tester.widgetList<RestBadge>(badges)) badge.days],
      [1, Rarity.legend.restDays],
      reason: 'the one back soonest first',
    );
    expect(find.text('Resting, back tomorrow'), findsOneWidget);
    expect(find.text('Resting, back in ${Rarity.legend.restDays} days'), findsOneWidget);
    expect(find.text('${Rarity.legend.restDays}d'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });
}
