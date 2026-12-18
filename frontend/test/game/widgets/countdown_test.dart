import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/countdown.dart';

void main() {
  testWidgets('counts down every second and calls back once at zero', (tester) async {
    var done = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Countdown(
            endsAt: DateTime.now().add(const Duration(seconds: 65, milliseconds: 500)),
            label: 'Day 2',
            onDone: () => done++,
          ),
        ),
      ),
    );
    expect(find.text('Day 2 · 1:05 left'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(done, 0);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Countdown(
            endsAt: DateTime.now().subtract(const Duration(seconds: 1)),
            onDone: () => done++,
          ),
        ),
      ),
    );
    expect(find.text('0:00 left'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(done, 1, reason: 'once');
    await tester.pumpWidget(const SizedBox());
  });

  test('days left, then hours, minutes and seconds on the final day', () {
    expect(Countdown.daysLeft(const Duration(days: 6, hours: 12)), '6 days left');
    expect(Countdown.daysLeft(const Duration(days: 2)), '2 days left');
    expect(Countdown.daysLeft(const Duration(days: 1, minutes: 1)), '1 day left');
    expect(
      Countdown.daysLeft(const Duration(hours: 23, minutes: 59, seconds: 59)),
      'Ends in 23:59:59',
    );
    expect(
      Countdown.daysLeft(const Duration(hours: 13, minutes: 4, seconds: 59)),
      'Ends in 13:04:59',
    );
    expect(Countdown.daysLeft(Duration.zero), 'Ends in 00:00:00');
  });

  testWidgets('turns red once less than urgentWithin is left', (tester) async {
    Future<Color?> background(Duration left) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Countdown(
              endsAt: DateTime.now().add(left),
              format: Countdown.daysLeft,
              urgentWithin: const Duration(days: 1),
            ),
          ),
        ),
      );
      return tester.widget<Chip>(find.byType(Chip)).backgroundColor;
    }

    expect(await background(const Duration(days: 2)), isNull);
    final red = await background(const Duration(hours: 5));
    expect(red, Theme.of(tester.element(find.byType(Chip))).colorScheme.error);
    await tester.pumpWidget(const SizedBox());
  });
}
