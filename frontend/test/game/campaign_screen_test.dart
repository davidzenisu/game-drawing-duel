import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/screens/campaign_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/hub_tile.dart';

import 'package:frontend/mockup/mock_game_session.dart';
import 'package:frontend/theme/palette.dart';

import '../helpers.dart';
import '../mockup/mock_campaign_test.dart' show RichGame;

void main() {
  testWidgets('earned medals are filled in their color, the ones still to win a dim outline', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MedalRow(earned: {CampaignMedal.twist})));
    final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
    expect(icons, hasLength(CampaignMedal.values.length));
    for (final (i, medal) in CampaignMedal.values.indexed) {
      final earned = medal == CampaignMedal.twist;
      expect(icons[i].icon, earned ? Icons.military_tech_rounded : Icons.military_tech_outlined);
      expect(icons[i].color, earned ? medalColor(medal.stars) : Colors.white24);
    }
  });

  testWidgets("a stage's card pack is lit once won, a dim outline until then", (tester) async {
    for (final won in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: CardPackIcon(won: won, unwon: Colors.white24),
        ),
      );
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, won ? Icons.card_giftcard_rounded : Icons.card_giftcard_outlined);
      expect(icon.color, won ? AppPalette.rarityLegend : Colors.white24);
    }
    expect(const StageProgress(medals: {CampaignMedal.twist}).cardPackWon, isFalse);
    expect(StageProgress(medals: CampaignMedal.values.toSet()).cardPackWon, isTrue);
  });

  testWidgets("a world and its stage show their card pack won for all three medals", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
    final world = (await game.campaignWorlds()).single;
    game.earnAllMedals(world.week, 1);

    await tester.pumpWidget(MaterialApp(home: CampaignScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.textContaining('· 1 of ${world.stages.length} card packs'), findsOneWidget);
    await tester.tap(find.text(world.title));
    await tester.pumpAndSettle();
    Finder packIcon(String label) =>
        find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);
    expect(packIcon('Card pack won'), findsOneWidget);
    expect(packIcon('Card pack not won yet'), findsNWidgets(world.stages.length - 1));
    await tester.tap(find.text(world.stages.first.title));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Won'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Won'), findsOneWidget);
  });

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
    await tester.scrollUntilVisible(
      find.text('Campaign'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.getTopLeft(find.text('Campaign')).dy,
      greaterThan(tester.getTopLeft(find.text('Heroes')).dy),
      reason: 'below Heroes',
    );
    // The Next day button floats over the bottom of the hub.
    tester.widget<HubTile>(find.widgetWithText(HubTile, 'Campaign')).onTap!();
    await tester.pumpAndSettle();
    expect(
      find.text(
        "Week 1's world opens once its Arena is decided, on the Monday of week 3. "
        'A week without challengers left gets none.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('every player sees the campaign, with its intro the first time', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: _NoAdmin.new, day: 2);
    for (final tutorial in Tutorial.values) {
      if (tutorial != Tutorial.campaign) await game.markTutorialSeen(tutorial.key);
    }
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pumpAndSettle();
    tester.widget<HubTile>(find.widgetWithText(HubTile, 'Campaign')).onTap!();
    await tester.pumpAndSettle();
    expect(find.text(Tutorial.campaign.pages.first.title), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the intro fits a phone');
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(game.tutorialsSeen, contains(Tutorial.campaign.key));
    expect(find.byType(CampaignScreen), findsOneWidget);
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

  testWidgets('a world, its stages, and a fight with heroes picked from your roster', (
    tester,
  ) async {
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
    expect(find.text(world.title), findsOneWidget, reason: 'presented by its Arena winner');
    expect(find.text('Win rates of this world'), findsOneWidget);
    for (final rate in world.winRates.rates.where((r) => r.extraStars > 0)) {
      expect(
        find.text('${rate.player.name} +${rate.extraStars} ★ vs ${rate.against.name}'),
        findsOneWidget,
      );
    }
    expect(find.text(stage.subtitle), findsOneWidget);
    if (world.stages.length > 1) expect(find.text('Clear stage 1 first'), findsOneWidget);

    await tester.tap(find.text(stage.title));
    await tester.pumpAndSettle();
    expect(find.text('Medals'), findsOneWidget);
    expect(find.text('Photo Finish'), findsOneWidget);
    expect(find.text(stage.twist.label), findsOneWidget);
    expect(find.text('Thrifty'), findsOneWidget);
    expect(find.text('Card pack: all three medals'), findsOneWidget);
    expect(find.textContaining('none for one or two'), findsOneWidget, reason: 'a single pack');
    expect(find.text('0 of 3 medals'), findsOneWidget, reason: 'not won yet');
    await tester.scrollUntilVisible(
      find.text('Win rates of this world'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Win rates of this world'),
      findsOneWidget,
      reason: 'beneath the boss, to check against it',
    );

    // The boss's ability.
    expect(find.text('Boss ability: ${stage.ability!.label}'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.sports_martial_arts_rounded));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('${stage.fights.first.stars} ★'),
      findsWidgets,
      reason: 'its stars are shown',
    );
    expect(
      find.textContaining('Boss ability:'),
      stage.fights.length == 1 ? findsOneWidget : findsNothing,
    );

    // A team that wins the first fight.
    final team = game.team(world, stage);
    const most = 4;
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
        find.text(
          '1 of ${stage.fights.length} won · ${team.length} hero${team.length == 1 ? '' : 'es'} used',
        ),
        findsOneWidget,
      );
      expect(find.text('Start over'), findsOneWidget);

      // A hero that fought this attempt can't be picked again: tapping it
      // says why.
      await tester.ensureVisible(find.text('Fight 2 of ${stage.fights.length}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fight 2 of ${stage.fights.length}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heroes'));
      await tester.pumpAndSettle();
      final used = team.first.card.title;
      await tester.scrollUntilVisible(
        find.text('Fought this stage'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('Fought this stage').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fought this stage').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing, reason: 'no popup to close');
      expect(
        find.widgetWithText(
          SnackBar,
          '$used already fought in this attempt: each hero fights once per stage. '
          'Start over to have every hero back.',
        ),
        findsOneWidget,
      );
      // Gone with the next tap anywhere.
      await tester.tap(find.textContaining('Your heroes ·'));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    }
  });

  testWidgets('sharing a hero, and borrowing one for a stage, shown in the roster', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: RichGame.new, day: 15, drawing: true) as RichGame;
    final world = (await game.campaignWorlds()).single;
    final stage = world.stages.first;

    await tester.pumpWidget(MaterialApp(home: CampaignScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('Your shared hero'), findsOneWidget);
    expect(find.text('None shared yet.'), findsOneWidget);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    final inGrid = find.descendant(of: find.byType(HeroGrid), matching: find.byType(Standee));
    expect(inGrid, findsWidgets);
    expect(
      tester.widgetList<Standee>(inGrid).every((s) => s.still),
      isTrue,
      reason: 'upgrades show still in a grid',
    );
    final mine = game.collection.first;
    await tester.tap(find.text(mine.card.title).first);
    await tester.pumpAndSettle();
    expect(game.campaignSharing.yours?.hero.card.id, mine.card.id);
    expect(find.text('${mine.card.subject}, ${mine.card.title}'), findsOneWidget);

    await tester.tap(find.text(world.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(stage.title));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Supporting hero: none'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Borrow'));
    await tester.pumpAndSettle();
    final shared = game.campaignSharing.others.firstWhere((s) => !s.owned);
    await tester.tap(find.text("${shared.owner.name}'s hero"));
    await tester.pumpAndSettle();
    expect(find.text("Supporting hero: ${shared.owner.name}'s"), findsOneWidget);
    expect(find.text('Change'), findsOneWidget, reason: 'before the first fight');

    // In the roster, first, as the owner's.
    await tester.ensureVisible(find.byIcon(Icons.sports_martial_arts_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.sports_martial_arts_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heroes'));
    await tester.pumpAndSettle();
    final challengers = {for (final f in stage.fights.first.foes) f.card.subject};
    expect(
      find.text(
        challengers.contains(shared.hero.card.subject)
            ? '${shared.hero.card.subject} is a challenger'
            : "${shared.owner.name}'s hero",
      ),
      findsOneWidget,
    );
  });
}

/// A mockup game played by someone who doesn't manage servers.
class _NoAdmin extends MockGameSession {
  _NoAdmin() : super(seed: 1, launchDate: firstMonday);

  @override
  bool get canManageServers => false;
}
