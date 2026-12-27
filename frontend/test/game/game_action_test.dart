import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/widgets/game_action.dart';

void main() {
  Future<void> send(WidgetTester tester, Object? error) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: Builder(
                      builder: (context) => TextButton(
                        onPressed: () => runDayAction(context, () async {
                          if (error != null) throw error;
                        }),
                        child: const Text('Send'),
                      ),
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
  }

  testWidgets("a day's step closes its screen once that day is over, saying why", (tester) async {
    await send(tester, const DayOver('A new day has started'));
    expect(find.text('Send'), findsNothing);
    expect(find.textContaining('A new day has started'), findsOneWidget);
  });

  testWidgets('it stays open after any other error', (tester) async {
    await send(tester, StateError('Offline'));
    expect(find.text('Send'), findsOneWidget);
  });
}
