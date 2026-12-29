import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/pack_reveal_screen.dart';
import 'package:frontend/game/sound.dart';
import 'package:frontend/game/widgets/booster_pack.dart';
import 'package:frontend/game/widgets/collectible_card.dart';

import '../helpers.dart';

const _names = ['Sam', 'Kim', 'Alex'];

TradingCard _card(int i, CardRarity rarity) => TradingCard(
  id: 'card $i',
  card: CharacterCard(
    id: 'hero $i',
    subject: _names[i],
    title: 'the Brave',
    rarity: Rarity.basic,
    prompt: 'Prompt',
    artist: 'Pat',
    sketch: doodle,
  ),
  week: 7,
  day: 22,
  role: CardRole.enemy,
  stars: 3,
  rarity: rarity,
  theme: DailyTheme.values.first,
  season: 1,
  number: i + 1,
);

/// A pack with a dud, an enemy and a boss.
final _pack = [_card(0, CardRarity.dud), _card(1, CardRarity.enemy), _card(2, CardRarity.boss)];

/// Lets [time] pass frame by frame, so chained animations follow each other.
Future<void> _wait(WidgetTester tester, Duration time) async {
  for (var passed = Duration.zero; passed < time; passed += const Duration(milliseconds: 50)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Opens the pack's reveal from a button, and tells whether it closed again.
Future<ValueNotifier<bool>> _open(
  WidgetTester tester, {
  List<TradingCard>? cards,
  int? week = 3,
  Set<String> newCards = const {},
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final closed = ValueNotifier(false);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PackRevealScreen(
                  cards: cards ?? _pack,
                  weekOf: (day) => (day / 7).ceil(),
                  week: week,
                  newCards: newCards,
                ),
              ),
            );
            closed.value = true;
          },
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pump();
  // The page slides in and the pack lands.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 700));
  return closed;
}

BoosterPack _thePack(WidgetTester tester) => tester.widget<BoosterPack>(find.byType(BoosterPack));

/// Swipes [by] to the right across the middle of the screen, ripping the
/// seam that far.
Future<void> _swipe(WidgetTester tester, {double by = 360}) async {
  final gesture = await tester.startGesture(const Offset(20, 420));
  for (var moved = 0.0; moved < by; moved += 20) {
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pump();
}

/// The haptic feedback and the buzzes, with their length, asked of the phone.
List<String> _buzzes(WidgetTester tester) {
  final buzzes = <String>[];
  const buzzer = MethodChannel('com.luvdav.drawing/buzz');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(buzzer, (call) async {
    buzzes.add('${call.method} ${call.arguments}');
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(buzzer, null));
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
    call,
  ) async {
    if (call.method.startsWith('HapticFeedback')) {
      buzzes.add('${call.method} ${call.arguments ?? ''}'.trim());
    }
    return null;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return buzzes;
}

void main() {
  test('a dud opens like a basic pull, an enemy like a hero, a boss like a legend', () {
    expect(
      [for (final rarity in CardRarity.values) revealRarity(rarity)],
      [Rarity.basic, Rarity.hero, Rarity.legend],
    );
  });

  test("a pack's wrapper takes its week's colour, a different one each week", () {
    final colors = [
      for (var week = 1; week <= BoosterPack.colors.length; week++) BoosterPack.colorOf(week),
    ];
    expect(colors.toSet(), hasLength(colors.length));
    expect(BoosterPack.colorOf(BoosterPack.colors.length + 1), BoosterPack.colorOf(1));
  });

  testWidgets(
    "the pack drops in, printed with its week, and its seam can't be ripped until it has landed",
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: PackRevealScreen(cards: _pack, weekOf: (_) => 1, week: 3),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byIcon(Icons.touch_app_rounded), findsNothing, reason: 'no hint yet');
      await _swipe(tester);
      expect(_thePack(tester).rip, 0);
      await _wait(tester, const Duration(milliseconds: 700));
      expect(find.byIcon(Icons.touch_app_rounded), findsOneWidget);
      expect(_thePack(tester).week, 3);
      expect(find.text('3'), findsOneWidget);
      expect(find.text(ripHint), findsOneWidget);
      await _swipe(tester);
      expect(_thePack(tester).rip, 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'with sound effects on, the pack lands, tears, shakes and opens for its best card, then each card '
    'flips and sounds its rarity',
    (tester) async {
      sound.setEffects(true);
      addTearDown(() => sound.setEffects(false));
      sound.played.clear();
      await _open(tester);
      expect(sound.played, ['summon_land.mp3'], reason: 'the pack landed');
      await _swipe(tester);
      await _wait(tester, const Duration(seconds: 8));
      expect(sound.played, [
        'summon_land.mp3',
        'summon_tape.wav',
        'summon_cut.mp3',
        'summon_shake_legend.mp3',
        'summon_open_legend.mp3',
        'summon_beam_legend.mp3',
        'summon_flip.mp3',
        'summon_reveal_basic.mp3',
      ]);
      // On to the enemy.
      await tester.tapAt(const Offset(200, 420));
      await _wait(tester, const Duration(seconds: 2));
      expect(sound.played.skip(8), ['summon_flip.mp3', 'summon_reveal_hero.mp3']);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('with sound off, opening a pack plays nothing', (tester) async {
    sound.played.clear();
    await _open(tester);
    await _swipe(tester);
    await _wait(tester, const Duration(seconds: 6));
    expect(sound.played, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    "you rip the pack open, its best card's light peeks out, the cards come out face down and each one "
    'is revealed, then the pack',
    (tester) async {
      final buzzes = _buzzes(tester);
      // Kim's card is new to you.
      final closed = await _open(tester, newCards: {'card 1'});
      expect((_thePack(tester).rip, _thePack(tester).leak), (0, 0));

      // It waits for the rip: taps don't skip it.
      await tester.tapAt(const Offset(200, 420));
      await _wait(tester, const Duration(seconds: 2));
      expect(_thePack(tester).rip, 0);
      expect(find.byType(CollectibleCardBack), findsNothing);

      // Half way, white light shines out of the tear, the phone buzzing.
      await _swipe(tester, by: 120);
      var pack = _thePack(tester);
      expect(pack.rip, inInclusiveRange(0.3, 0.7));
      expect(
        (pack.glow, pack.leak),
        (Colors.white, pack.rip),
        reason: "the boss's red only comes at the end",
      );
      expect(buzzes.first, 'HapticFeedback.vibrate HapticFeedbackType.heavyImpact');

      // Through: the boss's red shines out, the strip flies off and it shakes.
      await _swipe(tester);
      pack = _thePack(tester);
      expect((pack.rip, pack.glow), (1, CardFrame.boss.gem));
      expect(find.text('Tap to hurry'), findsOneWidget);
      await _wait(tester, const Duration(milliseconds: 500));
      expect(_thePack(tester).fly, 1, reason: 'the strip is gone');
      expect(
        find.byType(CollectibleCardBack),
        findsNothing,
        reason: 'the cards are still in the pack',
      );
      final ripBuzzes = buzzes.length;

      // Then it opens with one heavy buzz, and the cards come out.
      await _wait(tester, const Duration(milliseconds: 1200));
      expect(buzzes.skip(ripBuzzes), ['buzz 800']);
      expect(find.byType(CollectibleCardBack), findsWidgets);
      await _wait(tester, const Duration(milliseconds: 2500));
      expect(find.byType(BoosterPack), findsNothing, reason: 'gone once the cards are out');
      expect(find.byType(CollectibleCardBack), findsNWidgets(TradingPost.packSize));
      final glows = tester
          .widgetList<CollectibleCardBack>(find.byType(CollectibleCardBack))
          .map((b) => b.glow!.withValues(alpha: 1));
      expect(glows, [
        for (final card in _pack) CardFrame.of(card.rarity).gem,
      ], reason: "each in its frame's colour");

      // Each card is revealed in turn.
      await _wait(tester, const Duration(seconds: 3));
      for (final (i, name) in _names.indexed) {
        expect(find.text('${i + 1} / ${_names.length}'), findsOneWidget);
        expect(find.widgetWithText(CollectibleCard, name), findsOneWidget);
        expect(find.text('New card!'), name == 'Kim' ? findsOneWidget : findsNothing);
        expect(find.text('Tap to continue'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'fits a phone');
        await tester.tap(find.text('Tap to continue'));
        await tester.pump();
        await _wait(tester, const Duration(milliseconds: 1700));
      }

      // Then the pack, to see each card again.
      expect(find.text('Your pack'), findsOneWidget);
      expect(find.byType(CollectibleCardTile), findsNWidgets(TradingPost.packSize));
      expect(find.byType(NewCardBadge), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(NewCardBadge),
          matching: find.byKey(const ValueKey('card 1')),
        ),
        findsOneWidget,
        reason: "on Kim's card",
      );
      await tester.tap(find.widgetWithText(CollectibleCardTile, 'Alex'));
      await tester.pump();
      expect(find.widgetWithText(CollectibleCard, 'Alex'), findsOneWidget);
      expect(find.text('3 / 3'), findsNothing);
      await tester.tap(find.text('Tap to continue'));
      await tester.pump();
      expect(find.byType(CollectibleCard), findsNothing);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(closed.value, isTrue);
    },
  );

  testWidgets(
    'a tap hurries the pack open and the cards out, and skip in a reveal skips the rest',
    (tester) async {
      await _open(tester);
      await _swipe(tester);
      // The pack opens at once, then the cards are out at once.
      await tester.tapAt(const Offset(200, 420));
      await tester.pump();
      await tester.tapAt(const Offset(200, 420));
      await tester.pump();
      expect(find.byType(BoosterPack), findsNothing);
      expect(find.byType(CollectibleCardBack), findsNWidgets(TradingPost.packSize));
      await tester.tapAt(const Offset(200, 420));
      await tester.pump();
      expect(find.text('1 / 3'), findsOneWidget);
      // The reveal's own, in front.
      await tester.tap(find.text('Skip').last);
      await tester.pump();
      expect(find.text('Your pack'), findsOneWidget);
      expect(find.byType(CollectibleCard), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('skip before ripping goes straight to the pack', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    expect(find.text('Your pack'), findsOneWidget);
    expect(find.byType(CollectibleCardTile), findsNWidgets(TradingPost.packSize));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the keyboard rips the pack open and moves on', (tester) async {
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _wait(tester, const Duration(milliseconds: 600));
    expect(_thePack(tester).rip, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with animations off, it shows the pack straight away', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: PackRevealScreen(cards: _pack, weekOf: (_) => 1),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Your pack'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
