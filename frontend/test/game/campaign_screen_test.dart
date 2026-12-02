import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/screens/campaign_screen.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';

import '../helpers.dart';
import '../mockup/mock_campaign_test.dart' show RichGame;

void main() {
  testWidgets('the heroes menu opens the campaign in the mockup', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.scrollUntilVisible(find.text('Campaign'), 200);
    await tester.tap(find.text('Campaign'));
    await tester.pumpAndSettle();
    expect(
      find.text('The first world opens once the Arena of week 1 is decided, on the Monday of week 3.'),
      findsOneWidget,
    );
  });

  testWidgets('a world, its stages, and a fight with heroes picked from your roster', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
    final world = (await game.campaignWorlds()).single;
    final stage = world.stages.first;

    await tester.pumpWidget(MaterialApp(home: CampaignScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(world.title));
    await tester.pumpAndSettle();
    expect(find.text(world.name), findsOneWidget);
    expect(find.text(stage.bossLine), findsOneWidget);
    if (world.stages.length > 1) expect(find.text('Clear stage 1 first'), findsOneWidget);

    await tester.tap(find.text(stage.title));
    await tester.pumpAndSettle();
    expect(find.text('Medals'), findsOneWidget);
    expect(find.text('Photo Finish'), findsOneWidget);
    expect(find.text(stage.twist.label), findsOneWidget);
    expect(find.text('Thrifty'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.sports_martial_arts_rounded));
    await tester.pumpAndSettle();
    expect(find.textContaining('${stage.fights.first.stars} ★'), findsWidgets, reason: 'its stars are shown');

    // Two legends of the same player can't be in one team.
    final [first, second, ...] = [for (final p in game.server.players) p.name];
    await tester.tap(find.text('Heroes'));
    await tester.pumpAndSettle();
    final roster = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.text('Legend $first 0'), 200, scrollable: roster);
    await tester.tap(find.text('Legend $first 0'));
    await tester.pumpAndSettle();
    expect(find.text('Your heroes · 1/4 picked'), findsOneWidget);
    expect(find.text('$first is in your team'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Legend $second 0'), 200, scrollable: roster);
    await tester.tap(find.text('Legend $second 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('a win'), findsOneWidget, reason: 'two legends beat the first challenger');

    await tester.tap(find.text('Fight 2/4'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FightReplayScreen), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byType(FightOutcome));
    await tester.pump();
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();

    // Back on the stage: one won, or the stage cleared if it had one fight.
    if (stage.fights.length == 1) {
      expect(find.text('Stage cleared!'), findsOneWidget);
    } else {
      expect(find.text('1 of ${stage.fights.length} won · 2 heroes used'), findsOneWidget);
      expect(find.text('Start over'), findsOneWidget);
    }
  });
}
