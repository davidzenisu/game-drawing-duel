import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/call_to_arms_screen.dart';
import 'package:frontend/game/screens/cards_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/screens/how_to_play_screen.dart';
import 'package:frontend/game/screens/trading_post_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/hub_tile.dart';
import 'package:frontend/game/widgets/trading_card_tile.dart';

import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

void main() {
  test('a card is common, silver or gold by its stars', () {
    expect(CardRarity.ofStars(3), CardRarity.common);
    expect(CardRarity.ofStars(5), CardRarity.common);
    expect(CardRarity.ofStars(6), CardRarity.silver);
    expect(CardRarity.ofStars(9), CardRarity.silver);
    expect(CardRarity.ofStars(10), CardRarity.gold);
  });

  test('speed mode has no Trading Post', () async {
    final game = await launchedGame(speed: true, day: 2);
    expect(game.tradingPost, isNull);
    expect(Unavailable.tradingPost(game), 'Speed mode has no Trading Post.');
  });

  testWidgets('accounts that don\'t manage servers see no Trading Post, nor its intro, for now', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: _NoAdmin.new, launchDate: firstMonday, day: 22);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    expect(game.tradingPost, isNull);
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('Trading Post'), findsNothing);
    tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.help_outline_rounded)).onPressed!();
    await tester.pumpAndSettle();
    expect(find.byType(HowToPlayScreen), findsOneWidget);
    expect(find.text(Tutorial.tradingPost.title), findsNothing);
    expect(find.text(Tutorial.campaign.title), findsOneWidget);
  });

  testWidgets('nor Cards under Heroes', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: _NoAdmin.new, day: 22);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    expect(find.text('Cards'), findsNothing);
    expect(find.text('Rewards'), findsOneWidget);
  });

  testWidgets('the hub shows the Trading Post below Campaign, closed until day 22', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    expect(game.tradingPost?.opensOn, 22);
    expect(game.tradingPost?.open, isFalse);
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Trading Post'), 200, scrollable: find.byType(Scrollable).first);
    expect(
      tester.getTopLeft(find.text('Trading Post')).dy,
      greaterThan(tester.getTopLeft(find.text('Campaign')).dy),
      reason: 'below Campaign',
    );
    final tile = tester.widget<HubTile>(find.widgetWithText(HubTile, 'Trading Post'));
    expect(tile.onTap, isNull, reason: 'closed');
    expect(tile.unavailable, contains('opens on day 22'));
  });

  testWidgets('a pack a day at the Trading Post', (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    expect(game.tradingPost?.open, isTrue);
    expect(game.tradingPost?.packReady, isTrue);

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('None yet'), findsOneWidget);
    await tester.tap(find.text('Open pack'));
    await tester.pumpAndSettle();
    expect(find.byType(TradingCardTile), findsNWidgets(TradingPost.packSize));
    expect(find.text('Open pack'), findsNothing, reason: 'once a day');
    expect(find.text('${TradingPost.packSize} cards'), findsOneWidget);
    expect(game.tradingPost?.packReady, isFalse);
    expect(tester.takeException(), isNull);

    final cards = await game.tradingPostCards();
    for (final card in cards.cards) {
      expect(card.week, 7, reason: "week 1's challengers, the only ones that reached it");
      expect(card.rarity, CardRarity.ofStars(card.stars));
    }
  });

  testWidgets('your cards under Heroes, Cards, by week, each once with its copies', (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await game.openCardPack();
    final cards = (await game.tradingPostCards()).cards;

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    tester.widget<HubTile>(find.widgetWithText(HubTile, 'Cards')).onTap!();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CardsScreen), findsOneWidget);
    expect(find.text('Week 1'), findsOneWidget);
    final distinct = {for (final c in cards) c.card.id};
    expect(find.byType(TradingCardTile, skipOffstage: false), findsNWidgets(distinct.length));
    final grouped = CardsScreen.byWeek(cards);
    expect(grouped.single.$2.fold(0, (sum, held) => sum + held.$2), TradingPost.packSize, reason: 'every copy counted');
  });

  test("every call to arms can be answered with the Trading Post's cards", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final calls = (await game.tradingPostCards()).calls;
    expect(calls, isNotEmpty, reason: "week 1's heroes call");
    // Every card a pack can hold: the first week's.
    final pool = [for (final card in game.cardPool) ArmyCard.of(card)];
    for (final call in calls) {
      expect(call.week, 7);
      expect(call.size, lessThanOrEqualTo(Army.sizes[call.heroStars]!));
      expect(call.wanted, hasLength(lessThanOrEqualTo(Army.wanted)));
      for (final wanted in call.wanted) {
        expect(wanted.role, isNot(CardRole.boss));
      }
      expect(Army.solve(call, pool), isNotNull, reason: call.hero.title);
    }
  });

  testWidgets('answering a call to arms with an army of your cards', (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    // Packs until your cards make up an army for a call.
    late CallToArms call;
    late List<ArmyCard> army;
    for (var i = 0; ; i++) {
      expect(i, lessThan(60), reason: 'an army within two months of packs');
      if (game.tradingPost!.packReady) await game.openCardPack();
      final post = await game.tradingPostCards();
      final yours = [for (final c in post.cards) ArmyCard.of(c)];
      final answerable = [
        for (final c in post.calls)
          if (Army.solve(c, yours) case final solved?) (c, solved),
      ];
      if (answerable.isNotEmpty) {
        (call, army) = answerable.first;
        break;
      }
      await game.advanceDay();
    }
    final copies = game.collection.where((o) => o.card.id == call.hero.id).firstOrNull?.copies ?? 0;

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    final title = "${call.hero.subject}'s ${call.hero.title}";
    await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Calls to arms'), findsOneWidget);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(CallToArmsScreen), findsOneWidget);
    expect(find.text('${call.size} cards, one per theme'), findsOneWidget);
    expect(find.text('0 / ${call.target} ★'), findsOneWidget);
    expect(find.text('Wanted'), findsNWidgets(call.wanted.length), reason: 'named silhouettes');
    for (final order in call.orders) {
      expect(find.text(order.kind.label), findsOneWidget);
    }
    FilledButton send() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send the army'));
    expect(send().onPressed, isNull, reason: 'not before every rule is met');

    for (final card in army) {
      final tile = find.byKey(ValueKey('army-card-${card.id}'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pump();
    }
    final stars = army.fold(0, (sum, c) => sum + c.stars);
    expect(find.text('$stars / ${call.target} ★'), findsOneWidget);
    expect(send().onPressed, isNotNull);
    send().onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send the army').last);
    await tester.pumpAndSettle();
    expect(find.text('${call.hero.title} joins you!'), findsOneWidget);
    await tester.tap(find.text('Welcome'));
    await tester.pumpAndSettle();

    expect(find.byType(CallToArmsScreen), findsNothing);
    expect(game.collection.firstWhere((o) => o.card.id == call.hero.id).copies, copies + 1);
    final after = await game.tradingPostCards();
    expect(after.calls.firstWhere((c) => c.id == call.id).answered, isTrue);
    expect(tester.takeException(), isNull);
  });
}

class _NoAdmin extends MockGameSession {
  _NoAdmin() : super(seed: 1, launchDate: firstMonday);

  @override
  bool get canManageServers => false;
}
