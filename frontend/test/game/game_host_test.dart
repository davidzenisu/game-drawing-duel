import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_host.dart';
import 'package:frontend/mockup/mock_game_session.dart';

void main() {
  testWidgets('without a page to reload, a new day starts the game over', (tester) async {
    final sessions = <MockGameSession>[];
    await tester.pumpWidget(
      GameHost(
        splash: false,
        newSession: () {
          sessions.add(MockGameSession(seed: 1));
          return sessions.last;
        },
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Menu'))));
    await tester.pumpAndSettle();
    expect(sessions, hasLength(1));

    // Each new day asks once more, not only the first.
    for (var day = 2; day <= 3; day++) {
      final before = clock.now();
      await tester.pump(const Duration(days: 1));
      await tester.pumpAndSettle();
      expect(clock.now().difference(before), greaterThanOrEqualTo(const Duration(days: 1)));
      expect(find.text('A new day has started'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(sessions, hasLength(day));
      expect(find.text('A new day has started'), findsNothing);
      expect(find.text('Menu'), findsNothing);
    }
  });
}
