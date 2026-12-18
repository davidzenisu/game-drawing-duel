import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/screens/fight_replay_screen.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/fight_stage.dart';
import 'package:frontend/theme/palette.dart';

import '../helpers.dart';

CharacterCard card(String id, String subject, [Rarity rarity = Rarity.hero]) => CharacterCard(
  id: id,
  subject: subject,
  title: 'Title $id',
  rarity: rarity,
  prompt: '',
  artist: 'Alex',
  sketch: doodle,
);

void main() {
  testWidgets('a campaign fight shows each challenger with its own nameplate and colored stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sam = card('s', 'Sam');
    Future<void> pump({List<ChallengerStars>? stars}) => tester.pumpWidget(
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
    Finder starsIn(Color color) => find.byWidgetPredicate((w) => w is Icon && w.color == color);
    Finder enemyStars() => find.byWidgetPredicate(
      (w) =>
          w is Icon &&
          [
            AppPalette.enemyOwnStar,
            AppPalette.enemyBoostStar,
            AppPalette.enemyArenaStar,
          ].contains(w.color),
    );

    await pump(
      stars: const [
        ChallengerStars(boost: 1, arena: 1),
        ChallengerStars(boost: 0),
        ChallengerStars(boost: 2, arena: 2),
      ],
    );
    expect(find.byType(Standee), findsNWidgets(3));
    expect(find.byType(Nameplate), findsNWidgets(3), reason: 'one below each challenger');
    expect(find.text('Kim'), findsOneWidget);
    expect(find.text('Sam'), findsNWidgets(2));
    expect(enemyStars(), findsNWidgets(5 + 3 + 7), reason: 'their stars on their nameplates');
    expect(
      starsIn(AppPalette.enemyOwnStar),
      findsNWidgets(9),
      reason: 'the 3 every challenger is drawn with, in purple',
    );
    expect(starsIn(AppPalette.enemyBoostStar), findsNWidgets(3), reason: 'boost stars in yellow');
    expect(starsIn(AppPalette.enemyArenaStar), findsNWidgets(3), reason: 'Arena stars in red');
    // On a nameplate: own, then boost, then Arena stars.
    final first = find.descendant(of: find.byType(Nameplate).first, matching: find.byType(Icon));
    expect(
      [for (final icon in tester.widgetList<Icon>(first)) icon.color],
      [
        ...List.filled(3, AppPalette.enemyOwnStar),
        AppPalette.enemyBoostStar,
        AppPalette.enemyArenaStar,
      ],
    );
    expect(find.textContaining('×'), findsNothing);
    // Each nameplate sits below its challenger.
    expect(
      tester.getTopLeft(find.byType(Nameplate).at(1)).dy,
      greaterThan(tester.getBottomLeft(find.byType(Standee).at(1)).dy),
    );

    // A daily fight keeps its layout: one nameplate beside the challenger,
    // its rarity's stars, no enemy ones.
    await pump();
    expect(find.byType(Nameplate), findsOneWidget);
    expect(enemyStars(), findsNothing);
  });

  testWidgets('the reveal of a campaign fight shows its challengers, Arena and ability stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fight = FightSetup(
      id: 'campaign',
      owner: const Player(id: 'p', name: 'Pat', isYou: true),
      challenger: card('s', 'Sam'),
      fighters: [
        FighterEntry(card: card('l', 'Alex', Rarity.legend), abilityStars: -4),
        FighterEntry(card: card('a', 'Jo', Rarity.adventurer)),
      ],
      day: 15,
      boostStars: 1,
      arenaStars: 1,
      companions: [card('k', 'Kim')],
      companionStarList: const [ChallengerStars(boost: 0)],
      campaign: true,
      bossAbilityStars: 2,
    );
    expect(fight.challengerTotal, 3 + 1 + 1 + 3 + 2);
    expect(fight.fighterTotal, 4 + 2 - 4);
    expect(fight.challengerStarList, const [
      ChallengerStars(boost: 1, arena: 1),
      ChallengerStars(boost: 0),
    ]);
    await tester.pumpWidget(MaterialApp(home: FightReplayScreen(fight: fight)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.byType(FightOutcome));
    await tester.pump();
    expect(find.text('Sam & Kim'), findsOneWidget);
    expect(find.textContaining('+1 from the Arena'), findsOneWidget);
    expect(find.textContaining('+3 from Kim'), findsOneWidget);
    expect(find.textContaining('+2 from its ability'), findsOneWidget);
    expect(find.textContaining('−4 ignored by the boss'), findsOneWidget);
    expect(find.text('The challengers win!'), findsOneWidget);
  });

  group('a daily fight page on a phone held upright', () {
    final axel = CharacterCard(
      id: 'a',
      subject: 'Axel',
      title: 'Banner for Axels Super Discount Vacation',
      rarity: Rarity.hero,
      prompt: '',
      artist: 'Alex',
      sketch: doodle,
    );
    Future<void> pump(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(title: const Text('Pick your fighters')),
            body: Column(
              children: [
                Expanded(
                  child: FightStage(
                    theme: DailyTheme.beach,
                    challenger: axel,
                    fighters: const [],
                    showEmptySlots: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('The challenger has 3 ★ plus the boosts it got yesterday.'),
                      const SizedBox(height: 8),
                      FilledButton(onPressed: () {}, child: const Text('Lock in')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    RenderParagraph title(WidgetTester tester) => tester.renderObject(find.text(axel.title));

    testWidgets('a long title takes the lines it needs beside the challenger', (tester) async {
      await pump(tester, const Size(412, 915));
      expect(title(tester).didExceedMaxLines, isFalse, reason: 'the whole title, no ellipsis');
      expect(tester.widget<Text>(find.text(axel.title)).maxLines, greaterThan(3));
      expect(
        tester.getBottomLeft(find.byType(Nameplate)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Add fighter').first).dy),
        reason: 'the nameplate stays above the fighters',
      );
      expect(
        tester.getBottomLeft(find.text('Lock in')).dy,
        lessThan(915),
        reason: 'the buttons in view',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
