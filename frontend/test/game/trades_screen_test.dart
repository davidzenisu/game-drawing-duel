import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/call_to_arms_screen.dart';
import 'package:frontend/game/screens/trade_offer_screen.dart';
import 'package:frontend/game/screens/trades_screen.dart';
import 'package:frontend/game/screens/trading_post_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/notification_board.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A game on day 22, the Trading Post's first, with today's pack opened.
Future<MockGameSession> _tradingGame({MockGameSession Function()? create}) async {
  final game = await launchedGame(create: create, launchDate: firstMonday, day: 22);
  for (final key in Tutorial.values.map((t) => t.key)) {
    await game.markTutorialSeen(key);
  }
  await game.openCardPack();
  return game;
}

void main() {
  test('in the mockup, your friends open packs, offer you trades and answer yours', () async {
    final game = await _tradingGame();
    expect(game.canTrade, isTrue);
    expect(game.tradingPost!.tradeOffers, 1, reason: "a friend's offer, once a day");
    var board = await game.trades();
    expect(board.tradesLeft, TradingPost.tradesPerDay);
    expect(board.traders, hasLength(game.server.players.length - 1));
    for (final trader in board.traders) {
      expect(trader.cards, hasLength(TradingPost.packSize), reason: "their day's pack");
    }
    final [offer] = board.offersForYou;
    expect(offer.incoming, isTrue);
    expect((offer.youGet.length, offer.youGive.length), (1, 1));
    expect(offer.expiresOn, game.day + TradingPost.tradeOfferDays);

    // Accepting it: the cards change hands.
    board = await game.answerTrade(offer, TradeAnswer.accept);
    expect(board.cards.map((c) => c.id), contains(offer.youGet.single.id));
    expect(board.cards.map((c) => c.id), isNot(contains(offer.youGive.single.id)));
    expect(board.answered.single.status, TradeStatus.accepted);
    expect(board.tradesLeft, TradingPost.tradesPerDay - 1);
    expect(game.tradingPost!.tradeOffers, 0);

    // A gift is accepted once you look again.
    final friend = board.traders.first;
    final gift = board.cards.first;
    board = await game.offerTrade(friend, offered: [gift], asked: const []);
    expect(board.yourOffers.single.status, TradeStatus.open);
    expect(board.inYourOffers, {gift.id});
    await expectLater(
      game.offerTrade(friend, offered: [gift], asked: const []),
      throwsStateError,
      reason: 'in another offer',
    );
    board = await game.trades();
    expect(board.yourOffers, isEmpty);
    expect(board.trades.first.status, TradeStatus.accepted);
    expect(board.cards.map((c) => c.id), isNot(contains(gift.id)));
    expect(board.traders.first.cards.map((c) => c.id), contains(gift.id));
    expect(board.tradesLeft, TradingPost.tradesPerDay - 2);

    // An unfair request is declined.
    final theirs = board.traders.first.cards.firstWhere((c) => c.id != gift.id);
    board = await game.offerTrade(board.traders.first, offered: const [], asked: [theirs]);
    expect(board.tradesLeft, 0);
    await expectLater(
      game.offerTrade(board.traders.first, offered: board.cards.take(1).toList(), asked: const []),
      throwsStateError,
      reason: 'a few trades a day',
    );
    board = await game.trades();
    expect(board.trades.first.status, TradeStatus.declined);

    await game.advanceDay();
    expect((await game.trades()).tradesLeft, TradingPost.tradesPerDay);
  });

  test('an offer expires after a few days', () async {
    final game = await _tradingGame();
    final offer = (await game.trades()).offersForYou.single;
    for (var i = 0; i < TradingPost.tradeOfferDays; i++) {
      await game.advanceDay();
    }
    final board = await game.trades();
    expect(board.trades.firstWhere((t) => t.id == offer.id).status, TradeStatus.expired);
  });

  testWidgets('accepting an offer and making one', (tester) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame();

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Trades'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(TradingPostScreen.tradesText(1)), findsOneWidget);
    await tester.tap(find.text('Trades'));
    await tester.pumpAndSettle();

    expect(find.byType(TradesScreen), findsOneWidget);
    expect(find.text(TradesScreen.tradesLeftText(TradingPost.tradesPerDay)), findsOneWidget);
    expect(find.text('Offers for you'), findsOneWidget);
    final offer = (await game.trades()).offersForYou.single;
    expect(find.text('From ${offer.partner.name}'), findsOneWidget);
    expect(find.text('Expires in ${TradingPost.tradeOfferDays} days'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Accept'));
    await tester.pumpAndSettle();
    expect(find.text('Offers for you'), findsNothing);
    expect(find.text('Lately'), findsOneWidget);
    expect(find.text(TradeStatus.accepted.label), findsOneWidget);
    expect(find.text(TradesScreen.tradesLeftText(TradingPost.tradesPerDay - 1)), findsOneWidget);

    // An offer to a friend: one of their cards for one of yours.
    final board = await game.trades();
    final friend = board.traders.first;
    await tester.tap(find.text(friend.player.name).first);
    await tester.pumpAndSettle();
    expect(find.byType(TradeOfferScreen), findsOneWidget);
    expect(find.text('Trade with ${friend.player.name}'), findsOneWidget);
    FilledButton send() => tester.widget<FilledButton>(find.byType(FilledButton).last);
    expect(send().onPressed, isNull, reason: 'nothing picked yet');
    await tester.tap(find.byKey(ValueKey('theirs-${friend.cards.first.id}')));
    await tester.pump();
    final yours = find.byKey(ValueKey('yours-${board.cards.first.id}'));
    await tester.ensureVisible(yours);
    await tester.tap(yours);
    await tester.pump();
    expect(find.text(TradeOfferScreen.summary(give: 1, get: 1)), findsOneWidget);
    await tester.tap(find.text('Send offer'));
    await tester.pumpAndSettle();

    expect(find.byType(TradeOfferScreen), findsNothing);
    expect(find.text('Your offers'), findsOneWidget);
    expect(find.text('To ${friend.player.name}'), findsOneWidget);
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(find.text('Your offers'), findsNothing);
    expect(find.text(TradeStatus.withdrawn.label), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notification board leads to the offers for you', (tester) async {
    final game = await _tradingGame();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [NotificationBoardButton(session: game)]),
        ),
      ),
    );
    expect(
      find.byTooltip('Notifications (${game.gifts.length + 1} new)'),
      findsOneWidget,
      reason: 'the offer counts',
    );
    await tester.tap(find.byType(NotificationBoardButton));
    await tester.pumpAndSettle();
    expect(find.text('A trade offer for you'), findsOneWidget);
    await tester.tap(find.text('A trade offer for you'));
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);
    expect(find.text('Offers for you'), findsOneWidget);
  });

  testWidgets('accounts that don\'t manage servers can\'t trade yet', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(create: _NoAdmin.new);
    expect(game.canTrade, isFalse);
    expect(game.tradingPost!.tradeOffers, 0);
    await expectLater(game.trades(), throwsStateError);
    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(TradingPostScreen.comingSoon),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Trades'), findsNothing);
  });

  testWidgets('a call to arms leads to trades for its wanted cards', (tester) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame();
    final post = await game.tradingPostCards();
    final call = post.calls.firstWhere(
      (c) => c.wanted.any((w) => !post.cards.any((card) => card.card.id == w.card.id)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: post.cards),
      ),
    );
    await tester.pumpAndSettle();
    final trade = find.text('Missing a wanted card? Trade for it');
    await tester.ensureVisible(trade);
    await tester.tap(trade);
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CallToArmsScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _NoAdmin extends MockGameSession {
  _NoAdmin() : super(seed: 1, launchDate: firstMonday);

  @override
  bool get canManageServers => false;
}
