import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/christmas.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/widgets/christmas_scenery.dart';
import 'package:frontend/game/widgets/themed_background.dart';

import '../helpers.dart';

final _decorations = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is ChristmasPainter,
);

void main() {
  test('Christmas is December 24 to 27, UTC', () {
    expect(Christmas.isOn(DateTime.utc(2026, 12, 23, 23, 59)), isFalse);
    expect(Christmas.isOn(DateTime.utc(2026, 12, 24)), isTrue);
    expect(Christmas.isOn(DateTime.utc(2026, 12, 27, 23, 59)), isTrue);
    expect(Christmas.isOn(DateTime.utc(2026, 12, 28)), isFalse);
    expect(Christmas.isOn(DateTime.utc(2026, 11, 25)), isFalse);
  });

  for (final (day, festive) in [(23, false), (25, true)]) {
    testWidgets('December $day: ${festive ? 'decorated' : 'plain'} scenery', (tester) async {
      await withClock(Clock.fixed(DateTime.utc(2026, 12, day, 12)), () async {
        for (final size in const [Size(390, 844), Size(1200, 700), Size(300, 60)]) {
          await tester.pumpWidget(
            Center(
              child: SizedBox.fromSize(
                size: size,
                child: const Directionality(
                  textDirection: TextDirection.ltr,
                  child: ThemedBackground(theme: DailyTheme.space, child: SizedBox()),
                ),
              ),
            ),
          );
          expect(_decorations, festive ? findsOneWidget : findsNothing);
          expect(tester.takeException(), isNull);
        }
      });
    });

    testWidgets('December $day: the hub ${festive ? 'greets' : "doesn't greet"}', (tester) async {
      final game = await launchedGame(launchDate: firstMonday);
      await withClock(Clock.fixed(DateTime.utc(2026, 12, day, 12)), () async {
        await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
        await tester.pump();
        expect(find.text(Christmas.greeting), festive ? findsOneWidget : findsNothing);
        expect(find.textContaining(game.theme.label), findsWidgets);
        await tester.pumpWidget(const SizedBox());
      });
    });
  }
}
