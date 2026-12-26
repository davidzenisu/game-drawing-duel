import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/progress.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:frontend/game/screens/collection_screen.dart';
import 'package:frontend/game/screens/progress_screen.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/rest_badge.dart';

import '../helpers.dart';

void main() {
  testWidgets('each upgrade shows its cost, and the next one how far along it is', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    // The shadow and the outline cost 1 + 2; one duplicate is left.
    final owned = game.collection.firstWhere((o) => o.card.rarity == Rarity.basic)
      ..copies = 5
      ..unlocked.addAll([UpgradeEffect.shadow, UpgradeEffect.outline]);
    expect(owned.costs, [1, 2, 3, 5, 7, 10]);
    expect(owned.nextUpgrade, UpgradeEffect.light);

    await tester.pumpWidget(
      MaterialApp(
        home: CharacterDetailScreen(controller: game, owned: owned),
      ),
    );
    // The effects keep animating, so the screen never settles.
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.text('1 duplicate'), findsOneWidget);
    expect(find.textContaining('28 to unlock them all'), findsOneWidget);
    for (final cost in [3, 5, 7, 10]) {
      expect(find.text('$cost ×'), findsOneWidget, reason: 'the locked steps show their cost');
    }
    expect(find.text('1/3 duplicates'), findsOneWidget);
    expect(
      tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value,
      closeTo(1 / 3, 1e-9),
    );
    // The mockup unlocks on credit.
    expect(find.text('Unlock on credit (3)'), findsOneWidget);

    owned.copies = 7;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: CharacterDetailScreen(controller: game, owned: owned),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Unlock (3 duplicates)'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('filters and sorts the collection', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final maxed = game.collection.firstWhere((o) => o.card.rarity == Rarity.basic);
    maxed
      ..copies = 40
      ..unlocked.addAll(maxed.path);
    final ready = game.collection.firstWhere((o) => o.card.rarity == Rarity.adventurer)..copies = 2;

    await tester.pumpWidget(MaterialApp(home: CollectionScreen(controller: game)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull, reason: 'fits a phone');

    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Iterable<String> shownIds() =>
        tester.widgetList<Standee>(find.byType(Standee)).map((s) => s.card.id);
    Iterable<Standee> shown() => tester.widgetList<Standee>(find.byType(Standee));
    expect(find.text('Maxed out'), findsNothing, reason: 'no maxed out filter');
    expect(find.text('fire'), findsNothing, reason: 'no element filters');

    await tap('Upgrade ready');
    expect(shownIds(), contains(ready.card.id));
    expect(shownIds(), isNot(contains(maxed.card.id)));
    // Its upgrade-ready icon sits under its nameplate, next to its copies,
    // closer to it than to the next row.
    final icon = find.byTooltip('Upgrade ready').first;
    final plate = tester.getRect(find.byType(Nameplate).first);
    final mark = tester.getRect(icon);
    expect(mark.top, greaterThan(plate.bottom));
    expect(mark.top - plate.bottom, lessThan(20));

    await tap('Not summoned');
    expect(shown(), isNotEmpty);
    expect(shown().every((s) => s.hidden), isTrue);

    // The opposite: only the ones you have.
    await tap('Summoned');
    expect(shown(), isNotEmpty);
    expect(shown().every((s) => !s.hidden), isTrue);
    expect(shownIds().toSet(), {for (final o in game.collection) o.card.id});
    await tap('Summoned');

    // A player's drawings: of them, or by them.
    final sam = game.server.players.firstWhere((p) => !p.isYou).name;
    await tap(sam);
    expect(shown(), isNotEmpty);
    expect(shown().every((s) => s.card.subject == sam), isTrue);
    await tap('Drawing of:');
    await tester.tap(find.text('Drawn by:').last);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), isNotEmpty);
    expect(shown().every((s) => s.card.artist == sam), isTrue);
    await tap('Anyone');

    await tester.tap(find.byTooltip('Sort'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(InkWell, 'Most copies').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(shownIds().first, maxed.card.id, reason: '40 copies');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'resting characters are greyed out with the days until they are back, last by default',
    (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(launchDate: firstMonday);
      for (var day = 1; day < LoopStep.fight; day++) {
        await game.advanceDay();
      }
      final legend = game.collection.firstWhere((o) => o.card.rarity == Rarity.legend);
      final basic = game.collection.firstWhere(
        (o) => o.card.rarity == Rarity.basic && o.card.subject != legend.card.subject,
      );
      await game.submitFighters([legend, basic]);

      Iterable<String> shownIds() =>
          tester.widgetList<Standee>(find.byType(Standee)).map((s) => s.card.id);
      List<int> badges() => [
        for (final badge in tester.widgetList<RestBadge>(find.byType(RestBadge))) badge.days,
      ];
      double opacityOf(OwnedCard owned) => tester
          .widgetList<Opacity>(
            find.ancestor(
              of: find.byWidgetPredicate((w) => w is Standee && w.card.id == owned.card.id),
              matching: find.byType(Opacity),
            ),
          )
          .fold(1.0, (opacity, o) => opacity * o.opacity);

      await tester.pumpWidget(MaterialApp(home: CollectionScreen(controller: game)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull, reason: 'fits a phone');
      // Sorted by cooldown: the ready ones first.
      expect(find.text('Cooldown'), findsNothing, reason: 'in the sort menu');
      expect(shownIds().first, isNot(anyOf(legend.card.id, basic.card.id)));
      expect(badges(), isEmpty, reason: 'the resting ones come last, out of sight');

      await tester.ensureVisible(find.text('Resting'));
      await tester.pump();
      await tester.tap(find.text('Resting'));
      await tester.pump(const Duration(milliseconds: 500));
      // Picked today, they rest from tomorrow on: a day more.
      expect(shownIds(), [basic.card.id, legend.card.id], reason: 'back soonest first');
      expect(badges(), [2, Rarity.legend.restDays + 1]);
      expect(find.byTooltip('Resting, back in 2 days'), findsOneWidget);
      expect(opacityOf(legend), lessThan(1), reason: 'greyed out');

      await game.advanceDay();
      await tester.pump(const Duration(milliseconds: 500));
      expect(badges(), [1, Rarity.legend.restDays]);
      expect(find.byTooltip('Resting, back tomorrow'), findsOneWidget);
      expect(find.byTooltip('Resting, back in ${Rarity.legend.restDays} days'), findsOneWidget);
      expect(find.text('${Rarity.legend.restDays}d'), findsOneWidget);

      // Its details say so too, but show it as it is.
      await tester.pumpWidget(
        MaterialApp(
          home: CharacterDetailScreen(controller: game, owned: legend),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.textContaining('resting, ${game.backOn(Rarity.legend.restDays)}'),
        findsOneWidget,
      );
      expect(game.backOn(Rarity.legend.restDays), startsWith('back on '));
      expect(opacityOf(legend), 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('unlocked effects can be switched off and on', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final owned = game.collection.firstWhere((o) => o.card.rarity == Rarity.basic)
      ..copies = 4
      ..unlocked.addAll([UpgradeEffect.shadow, UpgradeEffect.outline]);

    await tester.pumpWidget(
      MaterialApp(
        home: CharacterDetailScreen(controller: game, owned: owned),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(Switch), findsNWidgets(2), reason: 'one per unlocked effect');
    Standee standee() => tester.widget<Standee>(find.byType(Standee));
    expect(standee().effects, [UpgradeEffect.shadow, UpgradeEffect.outline]);

    await tester.tap(find.byTooltip('Hide Outline'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(owned.hidden, {UpgradeEffect.outline});
    expect(standee().effects, [UpgradeEffect.shadow]);
    expect(owned.unlocked, contains(UpgradeEffect.outline), reason: 'still unlocked');

    await tester.tap(find.byTooltip('Show Outline'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(owned.hidden, isEmpty);
    expect(standee().effects, [UpgradeEffect.shadow, UpgradeEffect.outline]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('unlocking an upgrade is celebrated', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final owned = game.collection.firstWhere((o) => o.card.rarity == Rarity.basic)..copies = 2;

    await tester.pumpWidget(
      MaterialApp(
        home: CharacterDetailScreen(controller: game, owned: owned),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final unlock = find.text('Unlock (1 duplicate)');
    await tester.ensureVisible(unlock);
    await tester.pump();
    await tester.tap(unlock);
    await tester.pump();
    // It scrolls back up to the character first.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(owned.unlocked, [UpgradeEffect.shadow]);
    expect(find.text('Shadow unlocked!'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(Standee)).dy, greaterThan(0), reason: 'in view');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Shadow unlocked!'), findsNothing, reason: 'it fades away');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the progress view sums up the collection', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final maxed = game.collection.firstWhere((o) => o.card.rarity == Rarity.basic);
    maxed
      ..copies = 1 + 28 + 2
      ..unlocked.addAll(maxed.path);

    await tester.pumpWidget(MaterialApp(home: CollectionScreen(controller: game)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byTooltip('Progress'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProgressScreen), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    final owned = game.collection.length;
    final ring = find.byType(CircularProgressIndicator);
    expect(
      find.descendant(
        of: find.ancestor(of: ring, matching: find.byType(Stack)),
        matching: find.text('$owned/${game.pool.length}'),
      ),
      findsOneWidget,
      reason: 'the ring shows the collected ones out of the pool',
    );
    expect(
      tester.widget<CircularProgressIndicator>(ring).value,
      closeTo(owned / game.pool.length, 1e-9),
    );
    final maxedOut = find
        .ancestor(of: find.text('Maxed out').first, matching: find.byType(Row))
        .first;
    expect(
      find.descendant(of: maxedOut, matching: find.text('1/$owned')),
      findsOneWidget,
      reason: 'one maxed out',
    );
    final spare = find.ancestor(of: find.text('Spare duplicates'), matching: find.byType(Row));
    expect(find.descendant(of: spare, matching: find.text('2')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("the progress view shows another player's progress", (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final sam = game.otherPlayers.firstWhere((p) => p.name == 'Sam');
    final theirs = (await game.playerProgress(sam)).values.fold(Progress.empty, (a, b) => a + b);

    await tester.pumpWidget(MaterialApp(home: ProgressScreen(controller: game)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('You'), findsOneWidget, reason: 'yours first');
    await tester.tap(find.text('You'));
    await tester.pumpAndSettle();
    for (final player in game.server.players.where((p) => !p.isYou)) {
      expect(find.text(player.name), findsWidgets, reason: 'every player of the server');
    }
    await tester.tap(find.text('Sam').last);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('${theirs.collected}/${theirs.inPool}'), findsWidgets);
    final spare = find.ancestor(of: find.text('Spare duplicates'), matching: find.byType(Row));
    expect(
      find.descendant(of: spare, matching: find.text('${theirs.spareDuplicates}')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the element can be changed for free once unlocked', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame();
    final owned = game.collection.firstWhere((o) => o.card.rarity == Rarity.adventurer);
    owned
      ..copies = 1 + 7 + 1
      ..unlocked.addAll(owned.path.take(owned.path.indexOf(UpgradeEffect.element) + 1))
      ..element = ElementKind.fire;

    await tester.pumpWidget(
      MaterialApp(
        home: CharacterDetailScreen(controller: game, owned: owned),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Change it any time, for free.'), findsOneWidget);
    final ice = find.text('ice');
    await tester.ensureVisible(ice);
    await tester.pump();
    await tester.tap(ice);
    await tester.pump(const Duration(milliseconds: 500));
    expect(owned.element, ElementKind.ice);
    expect(tester.widget<Standee>(find.byType(Standee)).element, ElementKind.ice);
    expect(owned.upgradePoints, 1, reason: 'no duplicates spent');
    await tester.pumpWidget(const SizedBox());
  });

  test('upgrades unlocked before a path grew keep their place', () {
    final card = CharacterCard(
      id: 'c',
      subject: 'S',
      title: 'T',
      rarity: Rarity.basic,
      prompt: 'Basic',
      artist: 'A',
      sketch: Sketch.empty,
    );
    // Basics used to unlock the light right after the shadow.
    final owned = OwnedCard(card)
      ..copies = 6
      ..unlocked.addAll([UpgradeEffect.shadow, UpgradeEffect.light]);
    expect(owned.nextUpgrade, UpgradeEffect.outline);
    expect(owned.upgradePoints, 6 - 1 - (1 + 3));
    expect(owned.nextUpgradeCost, 2);
    expect(owned.canUpgrade(), isFalse);
  });
}
