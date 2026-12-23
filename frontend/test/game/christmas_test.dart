import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/christmas.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/screens/boost_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/fight_setup_screen.dart';
import 'package:frontend/game/screens/gacha_screen.dart';
import 'package:frontend/game/screens/prompt_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/christmas_scenery.dart';
import 'package:frontend/game/widgets/themed_background.dart';
import 'package:frontend/mockup/mock_game_session.dart';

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

  testWidgets('decorations fit any size, and only show when asked for', (tester) async {
    for (final christmas in [false, true]) {
      for (final size in const [Size(390, 844), Size(1200, 700), Size(300, 60)]) {
        await tester.pumpWidget(
          Center(
            child: SizedBox.fromSize(
              size: size,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: ThemedBackground(
                  theme: DailyTheme.space,
                  christmas: christmas,
                  child: const SizedBox(),
                ),
              ),
            ),
          ),
        );
        expect(_decorations, christmas ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('the hub and the steps of Christmas challengers are decorated', (tester) async {
    // Day 1 is December 23.
    final game = await launchedGame(launchDate: DateTime.utc(2026, 12, 23, 12));
    Future<bool> decorated(Widget screen) async {
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: screen));
      await tester.pump();
      final found = _decorations.evaluate().isNotEmpty;
      await tester.pumpWidget(const SizedBox());
      return found;
    }

    final seen = <int, String>{};
    for (; game.day <= 9; await game.advanceDay()) {
      final prompt = game.promptToDraw;
      seen[22 + game.day] = [
        if (await decorated(DailyHubScreen(controller: game))) 'hub',
        if (await decorated(PromptScreen(controller: game))) 'prompt',
        if (prompt != null && game.isChristmas(prompt.day)) 'draw',
        if (game.boostTargets.isNotEmpty && await decorated(BoostScreen(controller: game))) 'boost',
        if (game.fightChallenger != null && await decorated(FightSetupScreen(controller: game)))
          'fight',
        if (await decorated(GachaScreen(controller: game))) 'summon',
      ].join(' ');
      // Tomorrow's boosts take a challenger of your own.
      if (prompt != null) await game.submitChallenger(doodle);
    }
    expect(seen, {
      23: '',
      24: 'hub prompt',
      25: 'hub prompt draw',
      26: 'hub prompt draw boost',
      27: 'hub prompt draw boost fight',
      28: 'draw boost fight',
      29: 'boost fight',
      30: 'fight',
      31: '',
    });
  });

  testWidgets('the mockup starts the Christmas days with a button', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday);
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    final usualHint = game.promptHint;
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pump();
    expect(find.text(Christmas.greeting), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text("Let's go"));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Christmas'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Today's steps are still open.
    await tester.tap(find.widgetWithText(FilledButton, 'Next day'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(game.day, 2);
    expect(find.text(Christmas.greeting), findsOneWidget);
    expect(_decorations, findsWidgets);
    expect(find.text('Christmas'), findsNothing, reason: 'on already');
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    await tester.pumpWidget(const SizedBox());

    final festive = <bool>[];
    final hints = <String?>{};
    for (var i = 0; i < Christmas.days; i++) {
      festive.add(game.isChristmas(game.day));
      hints.add(game.promptHint);
      await game.advanceDay();
    }
    expect(festive, everyElement(isTrue));
    expect(hints, hasLength(Christmas.days));
    expect(hints, isNot(contains(usualHint)));
    expect(game.isChristmas(game.day), isFalse, reason: 'over after four days');
    expect(game.canStartChristmas, isTrue);
  });

  test('the mockup button starts four days, even right before the real ones', () async {
    // Day 8 is Monday, December 21: the real Christmas days are 11 to 14.
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 12, 23, 12));
    await game.startOnDayEight('Pat');
    List<int> festive() => [
      for (var day = 1; day <= 20; day++)
        if (game.isChristmas(day)) day,
    ];
    expect(festive(), [11, 12, 13, 14]);
    await game.startChristmas();
    expect(festive(), [9, 10, 11, 12]);
  });
}
