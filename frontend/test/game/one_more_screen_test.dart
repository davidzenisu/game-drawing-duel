import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';

import '../helpers.dart';

void main() {
  testWidgets('after a win, the result offers One more, asks first, and it must be fought', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await tester.runAsync(wonFirstFight);
    final fight = game!.yourFight!;
    final offered = game.oneMoreChallenger!;

    Future<void> showResult() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => FightReplayScreen(fight: fight, rewardPulls: 1, controller: game),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      // The fight plays out, then its outcome shows.
      await tester.pumpAndSettle();
    }

    await showResult();
    expect(find.textContaining("held for today's win"), findsOneWidget);
    expect(find.byKey(const ValueKey('one-more')), findsOneWidget);

    // One more asks first; keeping the rewards changes nothing yet.
    await tester.tap(find.byKey(const ValueKey('one-more')));
    await tester.pumpAndSettle();
    expect(find.text('Fight One more?'), findsOneWidget);
    expect(find.textContaining('decided at random'), findsOneWidget);
    await tester.tap(find.text('Keep my rewards'));
    await tester.pumpAndSettle();
    expect(game.oneMoreAccepted, isFalse);

    // Confirmed, it opens the fighter picker against another challenger.
    await tester.tap(find.byKey(const ValueKey('one-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-one-more')));
    await tester.pumpAndSettle();
    expect(game.oneMoreAccepted, isTrue);
    expect(find.text('One more: double or nothing'), findsOneWidget);
    expect(find.textContaining('At stake: +1 pull'), findsOneWidget);
    expect(offered.id, isNot(fight.challenger.id));

    // Backing out asks first, and staying keeps picking.
    final (tickets, stars) = (game.tickets, game.stars);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Leave without fighting?'), findsOneWidget);
    await tester.tap(find.text('Keep picking'));
    await tester.pumpAndSettle();
    expect(find.text('One more: double or nothing'), findsOneWidget);

    // Leaving loses the rewards, and chance's fight shows.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-leave-one-more')));
    await tester.pumpAndSettle();
    expect(game.oneMoreAccepted, isFalse);
    expect(game.rewardsHeld, isFalse);
    expect((game.tickets, game.stars), (tickets, stars));
    expect(game.oneMoreFights.single.byChance, isTrue);
    expect(find.text('The fight'), findsOneWidget, reason: "chance's fight plays out");
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
