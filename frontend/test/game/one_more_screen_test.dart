import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';

import '../helpers.dart';

void main() {
  testWidgets('after a win, the result offers One more, and leaving it pays the held rewards', (tester) async {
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

    // One more opens the fighter picker against another challenger.
    await tester.tap(find.byKey(const ValueKey('one-more')));
    await tester.pumpAndSettle();
    expect(find.text('One more: double or nothing'), findsOneWidget);
    expect(find.textContaining('At stake: +1 pull'), findsOneWidget);
    expect(game.rewardsHeld, isTrue, reason: 'not stopped by going on');
    expect(offered.id, isNot(fight.challenger.id));

    // Backing out without fighting stops there: the rewards are paid.
    final tickets = game.tickets;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(game.rewardsHeld, isFalse);
    expect(game.tickets, tickets + 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
