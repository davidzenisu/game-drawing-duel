import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/fight_stage.dart';
import 'package:frontend/game/screens/campaign_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/hub_tile.dart';
import 'package:frontend/theme/palette.dart';

import '../helpers.dart';
import '../mockup/mock_campaign_test.dart' show RichGame;

void main() {
  testWidgets('the hub opens the campaign in the mockup, below Heroes', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Campaign'), 200, scrollable: find.byType(Scrollable).first);
    expect(
      tester.getTopLeft(find.text('Campaign')).dy,
      greaterThan(tester.getTopLeft(find.text('Heroes')).dy),
      reason: 'below Heroes',
    );
    // The Next day button floats over the bottom of the hub.
    tester.widget<HubTile>(find.widgetWithText(HubTile, 'Campaign')).onTap!();
    await tester.pumpAndSettle();
    expect(
      find.text('The first world opens once the Arena of week 1 is decided, on the Monday of week 3.'),
      findsOneWidget,
    );
  });

  testWidgets('the heroes menu has no campaign button any more', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    // The summon banner keeps sparkling: no settling.
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Hero List'), findsOneWidget);
    expect(find.text('Campaign'), findsNothing);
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
    expect(find.text('Win rates of this world'), findsOneWidget);
    for (final rate in world.winRates.rates.where((r) => r.extraStars > 0)) {
      expect(find.text('${rate.player.name} +${rate.extraStars} ★ vs ${rate.against.name}'), findsOneWidget);
    }
    expect(find.text(stage.bossLine), findsOneWidget);
    if (world.stages.length > 1) expect(find.text('Clear stage 1 first'), findsOneWidget);

    await tester.tap(find.text(stage.title));
    await tester.pumpAndSettle();
    expect(find.text('Medals'), findsOneWidget);
    expect(find.text('Photo Finish'), findsOneWidget);
    expect(find.text(stage.twist.label), findsOneWidget);
    expect(find.text('Thrifty'), findsOneWidget);

    // The rule card, and the way to the first fight: steady when there's
    // a choice.
    expect(find.text('Rule: ${stage.rule!.label}'), findsOneWidget);
    if (stage.riskyAt(0) case final risky?) {
      expect(find.textContaining('Risky: ${risky.names} · ${risky.stars} ★ · ${risky.reward!.label}'), findsOneWidget);
      await tester.tap(find.textContaining('Steady: '));
    } else {
      await tester.tap(find.byIcon(Icons.sports_martial_arts_rounded));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('${stage.fights.first.stars} ★'), findsWidgets, reason: 'its stars are shown');
    expect(find.textContaining('Rule: ${stage.rule!.label}.'), findsOneWidget);

    // A team that wins under the stage's rule.
    final team = game.team(world, stage);
    final most = stage.rule == CampaignRule.narrowPass ? 3 : 4;
    await tester.tap(find.text('Heroes'));
    await tester.pumpAndSettle();
    final roster = find.byType(Scrollable).last;
    for (final (i, hero) in team.indexed) {
      await tester.scrollUntilVisible(find.text(hero.card.title), 200, scrollable: roster);
      await tester.ensureVisible(find.text(hero.card.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text(hero.card.title));
      await tester.pumpAndSettle();
      expect(find.text('Your heroes · ${i + 1}/$most picked'), findsOneWidget);
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('a win'), findsOneWidget);

    await tester.tap(find.text('Fight ${team.length}/$most'));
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
      expect(
        find.text('1 of ${stage.fights.length} won · ${team.length} hero${team.length == 1 ? '' : 'es'} used'),
        findsOneWidget,
      );
      expect(find.text('Start over'), findsOneWidget);
    }
  });

  testWidgets('a campaign fight shows each challenger with its own nameplate and red stars', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    CharacterCard card(String id, String subject) => CharacterCard(
      id: id,
      subject: subject,
      title: 'Title $id',
      rarity: Rarity.hero,
      prompt: '',
      artist: 'Alex',
      sketch: doodle,
    );
    final sam = card('s', 'Sam');
    Future<void> pump({List<int>? stars}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FightStage(
            theme: DailyTheme.forest,
            challenger: sam,
            companions: stars == null ? const [] : [card('k', 'Kim'), sam],
            challengerStars: stars,
            fighters: const [],
            showEmptySlots: true,
          ),
        ),
      ),
    );
    Finder redStars() => find.byWidgetPredicate((w) => w is Icon && w.color == AppPalette.enemyStar);

    await pump(stars: [5, 3, 5]);
    expect(find.byType(Standee), findsNWidgets(3));
    expect(find.byType(Nameplate), findsNWidgets(3), reason: 'one below each challenger');
    expect(find.text('Kim'), findsOneWidget);
    expect(find.text('Sam'), findsNWidgets(2));
    expect(redStars(), findsNWidgets(13), reason: 'their stars on their nameplates, in red');
    expect(find.textContaining('×'), findsNothing);
    // Each nameplate sits below its challenger.
    expect(
      tester.getTopLeft(find.byType(Nameplate).at(1)).dy,
      greaterThan(tester.getBottomLeft(find.byType(Standee).at(1)).dy),
    );

    // A daily fight keeps its layout: one nameplate beside the challenger,
    // its rarity's stars, no red ones.
    await pump();
    expect(find.byType(Nameplate), findsOneWidget);
    expect(redStars(), findsNothing);
  });
}
