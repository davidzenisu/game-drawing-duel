import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/fight_setup_screen.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/rest_badge.dart';
import 'package:frontend/game/widgets/fight_stage.dart';
import 'package:frontend/game/widgets/hold_still.dart';

import '../helpers.dart';

void main() {
  testWidgets('picking fighters shows the stars their win rates add for you or the challenger', (
    tester,
  ) async {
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
        if (controller.collection.where((o) => o.card.title == owned.card.title).length != 1) {
          continue;
        }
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
    expect(
      find.descendant(of: find.byType(FightStage), matching: find.text(label)),
      findsOneWidget,
    );
    expect(
      find.text(
        change > 0
            ? 'Win rates: your fighters +$change ★'
            : 'Win rates: the challenger +${-change} ★',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'giving up asks first, then shows the result: a pull only against an unwinnable challenger',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = await launchedGame(launchDate: firstMonday, numberedTitles: true);
      while (controller.fightChallenger == null) {
        await controller.advanceDay();
      }
      final (tickets, stars) = (controller.tickets, controller.stars);
      await tester.pumpWidget(MaterialApp(home: FightSetupScreen(controller: controller)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('surrender')));
      await tester.pumpAndSettle();
      expect(find.text('Give up this fight?'), findsOneWidget);
      await tester.tap(find.text('Keep fighting'));
      await tester.pumpAndSettle();
      expect(controller.yourFight, isNull, reason: 'nothing happens without confirming');

      await tester.tap(find.byKey(const ValueKey('surrender')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-surrender')));
      await tester.pumpAndSettle();
      final fight = controller.yourFight!;
      expect(fight.surrendered, isTrue);
      expect(fight.fighters, isEmpty);
      expect(controller.canSurrender, isFalse, reason: 'once a day');
      expect(find.byType(FightReplayScreen), findsOneWidget);
      expect(find.text('You gave up'), findsOneWidget);
      expect(find.text('${fight.challenger.subject} wins!'), findsOneWidget);
      expect(controller.tickets, tickets + (fight.unwinnable ? 1 : 0));
      expect(controller.stars, stars, reason: 'never the stars');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a fight given up against an unwinnable challenger shows its pull without stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const card = CharacterCard(
      id: 'c',
      subject: 'Sam',
      title: 'Night Shift',
      rarity: Rarity.hero,
      prompt: 'Challenger',
      artist: 'Kim',
      sketch: Sketch.empty,
    );
    FightSetup givenUp(int boostStars) => FightSetup(
      id: 'f',
      owner: const Player(id: 'p', name: 'Alex', isYou: true),
      challenger: card,
      fighters: const [],
      day: 4,
      boostStars: boostStars,
      surrendered: true,
    );
    await tester.pumpWidget(
      MaterialApp(home: FightReplayScreen(fight: givenUp(13), rewardPulls: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('16 ★'), findsOneWidget);
    expect(find.text('+1 pull · no victory ★'), findsOneWidget);
    expect(find.textContaining('Unwinnable'), findsOneWidget);
    expect(find.text('Skip'), findsNothing, reason: 'nothing to play out');

    await tester.pumpWidget(
      MaterialApp(home: FightReplayScreen(fight: givenUp(12), rewardPulls: 1)),
    );
    await tester.pumpAndSettle();
    expect(find.text('15 ★'), findsOneWidget);
    expect(find.textContaining('pull ·'), findsNothing, reason: 'no pull below 16 stars');
    expect(find.textContaining('only earns a pull against 16 ★'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final textScale in [1.0, 1.3]) {
    testWidgets(
      'the challenger\'s player and a player in your team are greyed out, saying why (text × $textScale)',
      (tester) async {
        // A small Android phone.
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final controller = await launchedGame(launchDate: firstMonday, numberedTitles: true);
        for (var day = 1; day < LoopStep.fight; day++) {
          await controller.advanceDay();
        }
        final challenger = controller.fightChallenger!.subject;
        // Two of one player, each to find in the roster by its title.
        final bySubject = <String, List<OwnedCard>>{};
        for (final owned in controller.availableFighters) {
          if (controller.collection.where((o) => o.card.title == owned.card.title).length != 1) {
            continue;
          }
          bySubject.putIfAbsent(owned.card.subject, () => []).add(owned);
        }
        final [first, twin, ...] = bySubject.values.firstWhere((cards) => cards.length > 1);
        final subject = first.card.subject;
        expect(subject, isNot(challenger));
        final others =
            controller.availableFighters.where((o) => o.card.subject == subject).length - 1;
        final challengers = controller.collection.where(controller.portraysChallenger).length;
        expect(
          challengers,
          greaterThan(0),
          reason: 'you own a portrait of the challenger\'s player',
        );

        await tester.pumpWidget(MaterialApp(home: FightSetupScreen(controller: controller)));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Roster'));
        await tester.pumpAndSettle();
        final scrollable = find.byType(Scrollable).last;
        // Once picked, its title shows on the stage too.
        Finder inRoster(String text) => find.descendant(
          of: find.byType(GridView),
          matching: find.text(text, skipOffstage: false),
        );
        Finder labelled(String text) => find.text(text, skipOffstage: false);
        Future<void> tapLabel(String text) async {
          await tester.scrollUntilVisible(inRoster(text).first, 200, scrollable: scrollable);
          // All of the card in view, not only its edge.
          await tester.ensureVisible(inRoster(text).first);
          await tester.pumpAndSettle();
          await tester.tap(inRoster(text).first);
          await tester.pumpAndSettle();
        }

        String picked(int n) => 'Your roster · $n/${FightSetup.maxFighters} picked';

        // The challenger's player can't be picked, from the start.
        expect(labelled('Challenger'), findsNWidgets(challengers));
        await tapLabel('Challenger');
        expect(find.text(picked(0)), findsOneWidget);
        expect(
          find.text(
            "Today's challenger portrays $challenger: your fighters can't portray the challenger's player.",
          ),
          findsOneWidget,
        );

        await tapLabel(first.card.title);
        expect(find.text(picked(1)), findsOneWidget);
        // The twin can't be picked either, and says why.
        expect(labelled('In your team'), findsNWidgets(others));
        expect(labelled(twin.card.title), findsNothing);
        await tapLabel('In your team');
        expect(find.text(picked(1)), findsOneWidget);
        expect(
          find.text(
            'Your team already has a fighter portraying $subject: pick fighters of different players.',
          ),
          findsOneWidget,
        );

        // Every label fits its card in full, even in the test font, wider than
        // real ones: none is cut off.
        for (final element
            in find.descendant(of: find.byType(GridView), matching: find.byType(Text)).evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse, reason: paragraph.text.toPlainText());
        }

        // Freeing the slot makes them pickable again.
        await tapLabel(first.card.title);
        expect(labelled('In your team'), findsNothing);
        expect(tester.takeException(), isNull, reason: 'fits a phone');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('resting characters show the days until they are back, last in the roster', (
    tester,
  ) async {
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
    // A grid of many cards: their upgrades show still.
    final inRoster = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Standee));
    expect(inRoster, findsWidgets);
    expect(tester.widgetList<Standee>(inRoster).every((s) => s.still), isTrue);
    // Behind the roster, the stage holds still.
    expect(tester.widget<HoldStill>(find.byType(HoldStill)).still, isTrue);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<HoldStill>(find.byType(HoldStill)).still,
      isFalse,
      reason: 'moving again once closed',
    );
    await tester.pumpWidget(const SizedBox());
  });
}
