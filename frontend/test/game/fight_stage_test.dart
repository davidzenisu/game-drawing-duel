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
  testWidgets('a campaign fight shows each challenger with its own nameplate and red stars', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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

  testWidgets('the reveal of a campaign fight shows its challengers, Arena and ability stars', (tester) async {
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
      companionStarList: const [3],
      campaign: true,
      bossAbilityStars: 2,
    );
    expect(fight.challengerTotal, 3 + 1 + 1 + 3 + 2);
    expect(fight.fighterTotal, 4 + 2 - 4);
    expect(fight.challengerStarList, [5, 3]);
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

  group('a daily fight page on a phone', () {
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

    testWidgets('upright, a long title takes the lines it needs beside the challenger', (tester) async {
      await pump(tester, const Size(412, 915));
      expect(title(tester).didExceedMaxLines, isFalse, reason: 'the whole title, no ellipsis');
      expect(tester.widget<Text>(find.text(axel.title)).maxLines, greaterThan(3));
      expect(
        tester.getBottomLeft(find.byType(Nameplate)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.text('Add fighter').first).dy),
        reason: 'the nameplate stays above the fighters',
      );
      expect(tester.getBottomLeft(find.text('Lock in')).dy, lessThan(915), reason: 'the buttons in view');
      expect(tester.takeException(), isNull);
    });

    testWidgets('sideways, the fighters stand beside the challenger', (tester) async {
      await pump(tester, const Size(915, 412));
      expect(tester.takeException(), isNull, reason: 'nothing overflows');
      expect(find.byType(Scrollable), findsNothing);
      final slots = find.text('Add fighter');
      expect(slots, findsNWidgets(4));
      // The slots keep their frames, and their labels don't overlap.
      for (var i = 0; i < 3; i++) {
        expect(tester.getTopRight(slots.at(i)).dx, lessThan(tester.getTopLeft(slots.at(i + 1)).dx));
      }
      expect(tester.getSize(find.byIcon(Icons.add_rounded).first).height, greaterThan(0));
      // The challenger and its nameplate on the left, the fighters right of
      // them, all inside the stage.
      final plate = tester.getRect(find.byType(Nameplate));
      expect(tester.getTopLeft(slots.first).dx, greaterThan(plate.right));
      expect(tester.getRect(find.byType(Standee)).right, lessThan(plate.left));
      expect(plate.bottom, lessThanOrEqualTo(tester.getBottomLeft(find.byType(FightStage)).dy));
      expect(title(tester).didExceedMaxLines, isFalse, reason: 'the whole title');
      expect(tester.getBottomLeft(find.text('Lock in')).dy, lessThan(412), reason: 'the buttons in view');
    });
  });
}
