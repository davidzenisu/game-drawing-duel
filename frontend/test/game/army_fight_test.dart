import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/army_fight_screen.dart';
import 'package:frontend/game/screens/pull_reveal_screen.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/gacha_box.dart';
import 'package:frontend/game/widgets/themed_background.dart';

import '../helpers.dart';

CharacterCard _hero(String id) => CharacterCard(
  id: id,
  subject: 'Sam $id',
  title: 'the Brave',
  rarity: Rarity.basic,
  prompt: 'Prompt',
  artist: 'Alex',
  sketch: doodle,
);

TradingCard _card(int i, {CardRole role = CardRole.enemy}) => TradingCard(
  id: 'card $i',
  card: _hero('$i'),
  week: 14,
  day: 22,
  role: role,
  stars: 3,
  rarity: CardRarity.common,
  theme: DailyTheme.values[i % DailyTheme.values.length],
  season: 1,
  number: i + 1,
);

CallToArms _call({List<int> wanted = const [1, 2]}) => CallToArms(
  id: 'call',
  hero: _hero('hero'),
  heroStars: 9,
  week: 14,
  size: 7,
  target: 20,
  wanted: [
    for (final i in wanted)
      WantedCard(
        card: _hero('$i'),
        role: CardRole.enemy,
        stars: 3,
        rarity: CardRarity.common,
        theme: DailyTheme.values.first,
      ),
  ],
);

/// A boss, two wanted cards and four others.
final _army = [
  _card(3),
  _card(1),
  _card(0, role: CardRole.boss),
  _card(4),
  _card(2),
  _card(5),
  _card(6),
];

List<List<String>> _ids(List<List<TradingCard>> rows) => [
  for (final row in rows) [for (final c in row) c.id],
];

void main() {
  test('the army stands in rows: the boss, then the wanted cards, then the others', () {
    expect(_ids(ArmyFightScreen.rows(_call(), _army)), [
      ['card 0'],
      ['card 1', 'card 2'],
      ['card 3', 'card 4', 'card 5', 'card 6'],
    ]);
  });

  test('an empty row is left out', () {
    final noBoss = [
      for (final c in _army)
        if (c.role != CardRole.boss) c,
    ];
    expect(_ids(ArmyFightScreen.rows(_call(wanted: const []), noBoss)), [
      ['card 3', 'card 1', 'card 4', 'card 2', 'card 5', 'card 6'],
    ]);
  });

  testWidgets(
    "the army fights the hero on the boss's scenery, then the hero comes out of a CALL TO ARMS box",
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var closed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await ArmyFightScreen.show(context, call: _call(), army: _army, hero: _call().hero);
                closed = true;
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.byType(Standee),
        findsNWidgets(1 + _army.length),
        reason: 'the hero and its army',
      );
      expect(
        tester.widget<ThemedBackground>(find.byType(ThemedBackground)).theme,
        _army[2].theme,
        reason: "the boss's theme",
      );
      expect(find.textContaining('★'), findsNothing, reason: 'only life, no star totals');
      expect(tester.takeException(), isNull, reason: 'seven fit a phone');

      await tester.tap(find.text('Skip'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(ArmyFightScreen), findsNothing);
      expect(find.byType(PullRevealScreen), findsOneWidget);
      final box = tester.widget<GachaBox>(find.byType(GachaBox).first);
      expect((box.label, box.tape), ('CALL TO ARMS', GachaBox.callToArmsTape));

      await tester.tap(find.text('Skip'));
      await tester.pump();
      expect(find.text('Sam hero'), findsOneWidget);
      expect(find.text('New character!'), findsOneWidget);
      await tester.tap(find.text('Tap to continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(closed, isTrue, reason: 'back where it was sent from');
    },
  );

  testWidgets('with animations off, the hero comes out of its box straight away', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: ArmyFightScreen(call: _call(), army: _army, hero: _call().hero),
      ),
    );
    for (var i = 0; i < 10 && find.byType(PullRevealScreen).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PullRevealScreen), findsOneWidget);
    expect(
      find.descendant(of: find.byType(PullRevealScreen), matching: find.text('Sam hero')),
      findsOneWidget,
      reason: 'shown at once',
    );
  });
}
