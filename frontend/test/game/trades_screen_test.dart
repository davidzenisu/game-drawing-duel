import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/call_to_arms_screen.dart';
import 'package:frontend/game/screens/cards_screen.dart';
import 'package:frontend/game/screens/trade_offer_screen.dart';
import 'package:frontend/game/screens/trades_screen.dart';
import 'package:frontend/game/screens/trading_post_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/collectible_card.dart';
import 'package:frontend/game/widgets/tutorial_dialog.dart';
import 'package:frontend/game/widgets/notification_board.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

/// A game on day 22, the Trading Post's first, with today's pack opened.
Future<MockGameSession> _tradingGame({
  MockGameSession Function()? create,
  bool drawing = false,
  Set<Tutorial> unseen = const {},
}) async {
  final game = await launchedGame(
    create: create,
    launchDate: firstMonday,
    day: 22,
    drawing: drawing,
  );
  for (final tutorial in Tutorial.values) {
    if (!unseen.contains(tutorial)) await game.markTutorialSeen(tutorial.key);
  }
  await game.openCardPack();
  return game;
}

/// A game whose trades' needs a test sets; null fails to load them.
class _NeedsGame extends MockGameSession {
  // Fixed like the other games here: the days depend on the weekday.
  _NeedsGame() : super(seed: 1, launchDate: firstMonday);

  TradeNeeds? needs;

  @override
  Future<TradeNeeds> tradeNeeds(AlbumEntry wanted) async => needs ?? (throw StateError('offline'));
}

void main() {
  test('in the mockup, your friends put up trades and accept yours', () async {
    final game = await _tradingGame();
    var board = await game.trades();
    expect(board.tradesLeft, TradingPost.tradesPerDay);
    expect(board.cards, hasLength(TradingPost.packSize));
    final theirs = [...board.forYou, ...board.others];
    expect(theirs, hasLength(2), reason: 'a couple of friends put one up a day');
    for (final t in theirs) {
      expect(t.mine, isFalse);
      expect(t.wanted.kind, AlbumKind.card);
      expect(t.wanted.id, isNot(t.offered.card.id));
      expect(t.canAccept, board.cards.any((c) => c.card.id == t.wanted.id));
    }
    expect(game.tradingPost!.tradeOffers, board.forYou.length);

    // Your trade: a card you have for one you don't.
    final album = await game.cardAlbum();
    final given = board.cards.first;
    final wanted = album.firstWhere((e) => e.kind == AlbumKind.card && e.id != given.card.id);
    board = await game.offerTrade(given, wanted);
    final mine = board.yours.single;
    expect((mine.offered.id, mine.wanted.id), (given.id, wanted.id));
    expect(board.upForTrade, {given.id});
    expect(board.tradesLeft, TradingPost.tradesPerDay - 1);
    await expectLater(
      game.offerTrade(
        given,
        album.firstWhere((e) => e.kind == AlbumKind.card && e.id != wanted.id),
      ),
      throwsStateError,
      reason: 'up in another trade',
    );
    await expectLater(
      game.offerTrade(board.cards.last, album.firstWhere((e) => e.kind != AlbumKind.card)),
      throwsStateError,
      reason: 'only cards trade',
    );

    // Accepting a friend's, when you have the card they want.
    final acceptable = board.forYou.firstOrNull;
    if (acceptable != null) {
      board = await game.answerTrade(acceptable, TradeAnswer.accept);
      expect(board.cards.map((c) => c.id), contains(acceptable.offered.id));
      final done = board.lately.firstWhere((t) => t.id == acceptable.id);
      expect((done.status, done.receiver?.name), (TradeStatus.accepted, game.you.name));
    }

    // A friend who has the card you want accepts yours once you look again.
    board = await game.trades();
    final yours = board.trades.firstWhere((t) => t.id == mine.id);
    if (yours.status == TradeStatus.accepted) {
      expect(board.cards.map((c) => c.id), isNot(contains(given.id)));
      expect(board.cards.map((c) => c.card.id), contains(wanted.id));
    } else {
      expect(yours.status, TradeStatus.open, reason: 'nobody has it yet');
    }

    // A day stands for the 24 hours a trade stays open.
    await game.advanceDay();
    board = await game.trades();
    expect(board.tradesLeft, TradingPost.tradesPerDay);
    if (yours.isOpen) {
      expect(board.trades.firstWhere((t) => t.id == mine.id).status, TradeStatus.expired);
    }
  });

  testWidgets('a new trade: the card you want from the album, then yours to give', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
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
    await tester.tap(find.text('Trades'));
    await tester.pumpAndSettle();

    expect(find.byType(TradesScreen), findsOneWidget);
    expect(find.text(TradesScreen.tradesLeftText(TradingPost.tradesPerDay)), findsOneWidget);
    expect(find.byType(TradeTile), findsNWidgets(2), reason: "your friends' trades");

    await tester.tap(find.text('New trade'));
    await tester.pumpAndSettle();
    expect(find.text(CardsScreen.pickTitle), findsOneWidget);
    final board = await game.trades();
    final album = await game.cardAlbum();
    final wanted = album.firstWhere((e) => e.kind == AlbumKind.card && !e.owned);
    final tile = find.byKey(ValueKey('album-${wanted.id}'));
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    expect(
      find.descendant(of: tile, matching: find.text('${wanted.stars}')),
      findsOneWidget,
      reason: "a card you don't have shows its stars, to know what to give for it",
    );
    expect(wanted.artist, isNotNull);
    expect(
      find.descendant(of: tile, matching: find.text('by ${wanted.artist}')),
      findsOneWidget,
      reason: "and who drew it",
    );
    expect(
      find.descendant(
        of: find.descendant(of: tile, matching: find.byKey(const ValueKey('tile-holders'))),
        matching: find.text('${wanted.holders}'),
      ),
      findsOneWidget,
      reason: 'and how many players have it',
    );
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.byType(TradeOfferScreen), findsOneWidget);
    expect(find.text('Pick a card below'), findsOneWidget);
    expect(find.byKey(const ValueKey('blank-stars')), findsOneWidget, reason: 'You want');
    expect(find.byKey(const ValueKey('blank-artist')), findsOneWidget, reason: 'You want');
    FilledButton put() => tester.widget<FilledButton>(find.byType(FilledButton).last);
    expect(put().onPressed, isNull, reason: 'nothing picked yet');
    final given = board.cards.first;
    await tester.tap(find.byKey(ValueKey('yours-${given.card.id}')));
    await tester.pump();
    expect(find.text('Pick a card below'), findsNothing);
    expect(
      find.text('×${board.copiesOf(given.card.id)}'),
      findsAtLeastNWidgets(2),
      reason: 'in the grid and under You give',
    );
    expect(
      find.descendant(of: find.byType(CollectibleCardTile), matching: find.text(given.card.artist)),
      findsWidgets,
      reason: 'a card shows who drew it',
    );
    await tester.tap(find.text('Put up trade'));
    await tester.pumpAndSettle();

    expect(find.byType(TradeOfferScreen), findsNothing);
    expect(find.byType(CardsScreen), findsNothing);
    expect(find.text('Your trades (1)'), findsOneWidget);
    expect(find.text(TradesScreen.tradesLeftText(TradingPost.tradesPerDay - 1)), findsOneWidget);
    await tester.tap(find.text('Withdraw'));
    await tester.pumpAndSettle();
    expect(find.text('Your trades (1)'), findsNothing);
    expect(find.text(TradeStatus.withdrawn.label), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renewing your trades, open or expired lately', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame();
    var board = await game.trades();
    final given = board.cards.first;
    final wanted = (await game.cardAlbum()).firstWhere((e) => e.kind == AlbumKind.card && !e.owned);
    await game.offerTrade(given, wanted);
    board = await game.trades();
    expect(board.yours, hasLength(1), reason: 'no friend has the card to accept it');
    final left = board.tradesLeft;
    final old = board.yours.single;

    await tester.pumpWidget(MaterialApp(home: TradesScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('Withdraw'), findsOneWidget);
    await tester.tap(find.text('Renew'));
    await tester.pumpAndSettle();
    expect(find.text(TradesScreen.tradesLeftText(left - 1)), findsOneWidget);
    expect(find.text('Your trades (1)'), findsOneWidget);
    expect(find.textContaining('Lately'), findsNothing, reason: 'not two trades');
    board = await game.trades();
    final renewed = board.yours.single;
    expect(renewed.id, isNot(old.id));
    expect((renewed.offered.id, renewed.wanted.id), (given.id, wanted.id));

    // With no trades left today, only withdrawing works.
    while (board.tradesLeft > 0) {
      board = await game.answerTrade(board.yours.single, TradeAnswer.renew);
    }
    await expectLater(game.answerTrade(board.yours.single, TradeAnswer.renew), throwsStateError);
    expect((await game.trades()).yours, hasLength(1), reason: 'it stays up');
    await tester.pumpWidget(
      MaterialApp(
        home: TradesScreen(key: UniqueKey(), controller: game),
      ),
    );
    await tester.pumpAndSettle();
    TextButton button(String label) =>
        tester.widget(find.ancestor(of: find.text(label), matching: find.byType(TextButton)));
    expect(button('Renew').onPressed, isNull);
    expect(button('Withdraw').onPressed, isNotNull);

    // Once it expired, it can be put up again from Lately.
    await game.advanceDay();
    await tester.pumpWidget(
      MaterialApp(
        home: TradesScreen(key: UniqueKey(), controller: game),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(TradeStatus.expired.label), findsOneWidget);
    expect(find.text('Withdraw'), findsNothing);
    await tester.tap(find.text('Renew'));
    await tester.pumpAndSettle();
    expect(find.text(TradeStatus.expired.label), findsNothing);
    expect(find.text('Your trades (1)'), findsOneWidget);
    expect(find.text(TradesScreen.tradesLeftText(TradingPost.tradesPerDay - 1)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('how many players have the card you want', (tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(create: _NeedsGame.new);
    final board = await game.trades();
    final album = await game.cardAlbum();
    final mine = album.firstWhere((e) => e.kind == AlbumKind.card && e.owned);
    final missing = album.firstWhere((e) => e.kind == AlbumKind.card && !e.owned);
    expect(mine.holders, isNotNull, reason: 'for a card you have too');
    expect(album.where((e) => e.kind != AlbumKind.card).map((e) => e.holders).toSet(), {null});

    // On the tiles, only to trade: a card you have shows it while picking.
    final badge = find.byKey(const ValueKey('tile-holders'));
    Future<void> tile(AlbumEntry entry, {required bool forTrade}) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 170,
            height: 240,
            child: Material(
              child: AlbumTile(entry: entry, week: 1, forTrade: forTrade, onTap: () {}),
            ),
          ),
        ),
      ),
    );
    for (final entry in [mine, missing]) {
      await tile(entry, forTrade: true);
      expect(find.descendant(of: badge, matching: find.text('${entry.holders}')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Trade for ${entry.label} · ${entry.holdersText}')),
        findsOneWidget,
      );
      await tile(entry, forTrade: false);
      expect(badge, findsNothing);
    }

    // In words, below the card you want.
    final given = board.cards.first;
    AlbumEntry wanted(int? holders) => AlbumEntry(
      season: missing.season,
      number: missing.number,
      id: given.card.id,
      kind: missing.kind,
      day: missing.day,
      week: missing.week,
      title: missing.title,
      copies: 0,
      holders: holders,
      theme: missing.theme,
      role: missing.role,
      stars: missing.stars,
      cardRarity: missing.cardRarity,
    );
    Trade gives({required bool canAccept}) => Trade(
      id: 'theirs',
      owner: game.server.players.last,
      mine: false,
      offered: given,
      wanted: mine,
      status: TradeStatus.open,
      expiresAt: DateTime.now().add(const Duration(hours: 5)),
      canAccept: canAccept,
    );
    final kim = game.server.players.last.name;
    for (final (holders, trade, text) in [
      (2, null, '2 players have it'),
      (1, gives(canAccept: true), '1 player has it'),
      (0, null, 'Nobody has it to trade'),
      (0, gives(canAccept: false), '$kim gives it for ${mine.title}'),
      (0, gives(canAccept: true), '$kim gives it for your ${mine.title}'),
      (null, null, null),
    ]) {
      for (final size in const [Size(400, 1000), Size(1000, 500)]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          MaterialApp(
            home: TradeOfferScreen(
              key: UniqueKey(),
              controller: game,
              board: TradeBoard(tradesLeft: 3, trades: [?trade], cards: board.cards),
              wanted: wanted(holders),
            ),
          ),
        );
        final note = find.byKey(const ValueKey('wanted-availability'));
        expect(text == null ? null : tester.widget<Text>(note).data, text);
        if (text == null) expect(note, findsNothing);
        expect(tester.takeException(), isNull, reason: '$text at $size');
      }
    }
  });

  test('in the mockup, how many friends with a card need yours', () async {
    final game = await _tradingGame();
    final mine = {for (final c in (await game.trades()).cards) c.card.id};
    final cards = (await game.cardAlbum()).where((e) => e.kind == AlbumKind.card);
    for (final wanted in cards) {
      final needs = await game.tradeNeeds(wanted);
      expect(needs.holders, wanted.holders);
      expect(needs.missing.keys.toSet(), mine);
      for (final n in needs.missing.values) {
        expect(n, inInclusiveRange(0, needs.holders));
      }
      if (mine.contains(wanted.id)) {
        expect(needs.missing[wanted.id], 0, reason: 'who has it has it');
      }
    }
  });

  testWidgets('each of your cards shows how many with the card you want need it', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(create: _NeedsGame.new) as _NeedsGame;
    final board = await game.trades();
    final mine = {for (final c in board.cards) c.card.id}.toList();
    final wanted = (await game.cardAlbum()).firstWhere((e) => e.kind == AlbumKind.card && !e.owned);
    final badge = find.byKey(const ValueKey('tile-need'));
    final note = find.byKey(const ValueKey('given-need'));
    Finder tile(String id) => find.byKey(ValueKey('yours-$id'));
    for (final size in const [Size(400, 1600), Size(1000, 900)]) {
      tester.view.physicalSize = size;
      Future<void> show(TradeNeeds? needs) async {
        game.needs = needs;
        await tester.pumpWidget(
          MaterialApp(
            home: TradeOfferScreen(
              key: UniqueKey(),
              controller: game,
              board: board,
              wanted: wanted,
            ),
          ),
        );
        await tester.pump();
      }

      await show(
        TradeNeeds(holders: 2, missing: {for (final (i, id) in mine.indexed) id: i == 0 ? 1 : 0}),
      );
      expect(badge, findsNWidgets(mine.length));
      Finder on(String id, String text) => find.descendant(of: tile(id), matching: find.text(text));
      expect(on(mine[0], '1/2'), findsOneWidget);
      expect(on(mine[1], '0/2'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp("1/2 don't have this card")), findsOneWidget);
      expect(find.text('2 players have it'), findsOneWidget, reason: 'the same players');
      expect(note, findsNothing, reason: 'none picked yet');
      for (final (id, text) in [(mine[0], '1/2'), (mine[1], '0/2')]) {
        await tester.tap(tile(id));
        await tester.pump();
        expect(tester.widget<Text>(note).data, "$text don't have this card");
      }
      expect(tester.takeException(), isNull, reason: 'at $size');

      // Nobody could give it, or it can't be loaded: the cards still work.
      for (final needs in [
        TradeNeeds(holders: 0, missing: {for (final id in mine) id: 0}),
        null,
      ]) {
        await show(needs);
        await tester.tap(tile(mine[0]));
        await tester.pump();
        expect(find.text('Pick a card below'), findsNothing);
        expect(badge, findsNothing);
        expect(note, findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
  });

  test('which trades can be renewed', () async {
    final game = await _tradingGame();
    final loaded = await game.trades();
    final card = loaded.cards.first;
    final wanted = (await game.cardAlbum()).firstWhere((e) => e.kind == AlbumKind.card);
    Trade trade(TradeStatus status, {bool mine = true}) => Trade(
      id: status.name,
      owner: game.you,
      mine: mine,
      offered: card,
      wanted: wanted,
      status: status,
      expiresAt: DateTime.now(),
    );
    bool can(Trade trade, {List<Trade> others = const [], List<TradingCard>? cards}) => TradeBoard(
      tradesLeft: 1,
      trades: [trade, ...others],
      cards: cards ?? [card],
    ).canRenew(trade);
    final expired = trade(TradeStatus.expired);
    expect(can(trade(TradeStatus.open)), isTrue);
    expect(can(trade(TradeStatus.open, mine: false)), isFalse);
    expect(can(expired), isTrue);
    expect(can(expired, cards: []), isFalse, reason: 'its card is gone');
    expect(can(expired, others: [trade(TradeStatus.open)]), isFalse, reason: 'up again already');
    for (final status in [TradeStatus.accepted, TradeStatus.withdrawn, TradeStatus.cancelled]) {
      expect(can(trade(status)), isFalse, reason: status.name);
    }
  });

  testWidgets("the album's blanks show their type, and a card's opens a trade for it", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(unseen: {Tutorial.trading});
    final album = await game.cardAlbum();
    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pumpAndSettle();
    Future<Finder> show(AlbumEntry entry) async {
      final tile = find.byKey(ValueKey('album-${entry.id}'));
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      return tile;
    }

    String typeOn(Finder tile) => tester
        .widget<Text>(
          find.descendant(
            of: find.descendant(of: tile, matching: find.byKey(const ValueKey('blank-type'))),
            matching: find.byType(Text),
          ),
        )
        .data!;

    final wanted = album.lastWhere((e) => e.kind == AlbumKind.card && !e.owned);
    final tile = await show(wanted);
    expect(typeOn(tile), wanted.role!.label);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text(Tutorial.trading.pages.first.title), findsOneWidget, reason: 'first time');
    Navigator.of(tester.element(find.byType(TutorialDialog))).pop();
    await tester.pumpAndSettle();
    expect(
      tester.widget<TradeOfferScreen>(find.byType(TradeOfferScreen)).wanted.id,
      wanted.id,
      reason: 'the card you want',
    );
    final given = (await game.trades()).cards.firstWhere((c) => c.card.id != wanted.id);
    await tester.tap(find.byKey(ValueKey('yours-${given.card.id}')));
    await tester.pump();
    await tester.tap(find.text('Put up trade'));
    await tester.pumpAndSettle();
    expect(find.byType(CardsScreen), findsOneWidget, reason: 'back in the album');
    expect(find.text('Your trade for ${wanted.title} is up.'), findsOneWidget);
    await tester.tap(find.text('See trades'));
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(TradesScreen))).pop();
    await tester.pumpAndSettle();

    // Heroes and setup drawings show their rarity, but don't trade.
    final other = album.lastWhere((e) => e.kind != AlbumKind.card && !e.owned);
    final blank = await show(other);
    expect(typeOn(blank), other.rarity!.label);
    expect(tester.widget<AlbumTile>(blank).onTap, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('accepting a trade you have the card for', (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A day whose friends' trades want a card you have.
    final game = await _tradingGame();
    var board = await game.trades();
    while (board.forYou.isEmpty) {
      await game.advanceDay();
      if (game.tradingPost!.packReady) await game.openCardPack();
      board = await game.trades();
    }
    final trade = board.forYou.first;
    final stars = game.stars;
    await tester.pumpWidget(MaterialApp(home: TradesScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('You can accept (${board.forYou.length})'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey('trade-${trade.id}')),
        matching: find.widgetWithText(FilledButton, 'Accept +1 ★'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('+1 star'), findsOneWidget, reason: 'celebrated right there');
    await tester.pumpAndSettle();
    expect(game.stars, stars + 1);
    expect(find.text('You accepted it'), findsOneWidget);
    expect((await game.trades()).cards.map((c) => c.id), contains(trade.offered.id));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notification board leads to the trades you can accept', (tester) async {
    final game = await _tradingGame();
    var board = await game.trades();
    while (board.forYou.isEmpty) {
      await game.advanceDay();
      board = await game.trades();
    }
    final count = board.forYou.length;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [NotificationBoardButton(session: game)]),
        ),
      ),
    );
    expect(
      find.byTooltip('Notifications (${game.gifts.length + count} new)'),
      findsOneWidget,
      reason: 'the trades count',
    );
    await tester.tap(find.byType(NotificationBoardButton));
    await tester.pumpAndSettle();
    final title = count == 1 ? 'A trade you can accept' : '$count trades you can accept';
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);
  });

  /// A game where a friend accepted your trade overnight.
  Future<(MockGameSession, AcceptedTrade)> acceptedOvernight() async {
    final game = await _tradingGame();
    final board = await game.trades();
    final given = board.cards.first;
    for (final wanted in (await game.cardAlbum()).where(
      (e) => e.kind == AlbumKind.card && e.id != given.card.id,
    )) {
      final trade = (await game.offerTrade(given, wanted)).yours.single;
      expect(game.tradingPost!.acceptedTrades, isEmpty);
      await game.advanceDay();
      final accepted = game.tradingPost!.acceptedTrades;
      if (accepted.isEmpty) continue;
      expect(accepted.single.id, trade.id);
      expect((accepted.single.gave, accepted.single.got), (given.card.title, wanted.title));
      return (game, accepted.single);
    }
    fail('No friend accepted.');
  }

  testWidgets('the notification board tells of your accepted trades until OK', (tester) async {
    final (game, trade) = await acceptedOvernight();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [NotificationBoardButton(session: game)]),
        ),
      ),
    );
    final waiting = game.gifts.length + game.tradingPost!.tradeOffers + 1;
    expect(find.byTooltip('Notifications ($waiting new)'), findsOneWidget);
    await tester.tap(find.byType(NotificationBoardButton));
    await tester.pumpAndSettle();
    final entry = find.byKey(ValueKey('accepted-${trade.id}'));
    expect(
      find.descendant(of: entry, matching: find.text('${trade.receiver.name} accepted your trade')),
      findsOneWidget,
    );
    expect(find.text('You gave ${trade.gave} and got ${trade.got}.'), findsOneWidget);
    await tester.tap(find.descendant(of: entry, matching: find.text('OK')));
    await tester.pumpAndSettle();
    expect(entry, findsNothing);
    expect(game.tradingPost!.acceptedTrades, isEmpty);
  });

  testWidgets('opening the trades marks your accepted ones as seen', (tester) async {
    final (game, trade) = await acceptedOvernight();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [NotificationBoardButton(session: game)]),
        ),
      ),
    );
    await tester.tap(find.byType(NotificationBoardButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${trade.receiver.name} accepted your trade'));
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);
    expect(game.tradingPost!.acceptedTrades, isEmpty);
  });

  testWidgets('every player trades, after an intro the first time', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(create: _NoAdmin.new, unseen: {Tutorial.trading});
    final board = await game.trades();
    expect(game.tradingPost!.tradeOffers, board.forYou.length);
    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Trades'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Trades'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialDialog), findsOneWidget);
    expect(find.text(Tutorial.trading.pages.first.title), findsOneWidget);
    Navigator.of(tester.element(find.byType(TutorialDialog))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(TradesScreen), findsOneWidget);

    // Only the first time.
    Navigator.of(tester.element(find.byType(TradesScreen))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trades'));
    await tester.pumpAndSettle();
    expect(find.byType(TutorialDialog), findsNothing);
    expect(find.byType(TradesScreen), findsOneWidget);
  });

  testWidgets('a call to arms puts up a trade for a wanted card you miss', (tester) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(drawing: true);
    final post = await game.tradingPostCards();
    final call = post.calls.firstWhere(
      (c) => c.wanted.any((w) => !post.cards.any((card) => card.card.id == w.card.id)),
    );
    final missing = call.wanted.firstWhere(
      (w) => !post.cards.any((card) => card.card.id == w.card.id),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: post.cards),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Missing ${missing.card.title}? Put up a trade for it'), findsOneWidget);
    // Its slot says so, and leads to the trade too.
    await tester.tap(find.text("You don't have this card").first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Put up a trade for it'));
    await tester.pumpAndSettle();
    expect(find.byType(TradeOfferScreen), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('yours-${post.cards.first.card.id}')));
    await tester.pump();
    await tester.tap(find.text('Put up trade'));
    await tester.pumpAndSettle();
    expect(find.byType(CallToArmsScreen), findsOneWidget);
    // Yours, open, or already accepted by a friend who has the card.
    expect(
      [
        for (final t in (await game.trades()).trades)
          if (t.mine) t.wanted.id,
      ],
      [missing.card.id],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('duplicates show once with their count, and a copy up for trade is kept apart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame();
    final loaded = await game.trades();
    final card = loaded.cards.first;
    TradingCard copy(String id, {bool sleeved = false}) => TradingCard(
      id: id,
      sleeved: sleeved,
      card: card.card,
      role: card.role,
      stars: card.stars,
      rarity: card.rarity,
      theme: card.theme,
      week: card.week,
      day: card.day,
      season: card.season,
      number: card.number,
    );
    final wanted = (await game.cardAlbum()).firstWhere(
      (e) => e.kind == AlbumKind.card && !e.owned && e.id != card.card.id,
    );
    Trade up(String id) => Trade(
      id: 'trade-$id',
      owner: game.you,
      mine: true,
      offered: copy(id),
      wanted: wanted,
      status: TradeStatus.open,
      expiresAt: DateTime.now().add(const Duration(hours: 5)),
      canAccept: false,
    );
    Future<void> show(List<Trade> trades, {List<TradingCard>? cards}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TradeOfferScreen(
            key: UniqueKey(),
            controller: game,
            board: TradeBoard(
              tradesLeft: 1,
              trades: trades,
              cards: cards ?? [copy('a'), copy('b')],
            ),
            wanted: wanted,
            calledFor: {card.card.id},
          ),
        ),
      );
      await tester.pump();
    }

    final tile = find.byKey(ValueKey('yours-${card.card.id}'));
    await show([up('a')]);
    expect(tile, findsOneWidget);
    expect(find.text('×2'), findsOneWidget);
    expect(find.text('Wanted · 1 up for trade'), findsOneWidget);
    await tester.tap(tile);
    await tester.pump();
    expect(find.text('Pick a card below'), findsNothing, reason: 'the other copy');

    await show([up('a'), up('b')]);
    expect(find.text('Wanted · Up for trade'), findsOneWidget);
    await tester.tap(tile);
    await tester.pump();
    expect(find.text('Pick a card below'), findsOneWidget, reason: 'none left to give');

    // A sleeved copy stays yours: only its duplicate trades.
    final sleeved = copy('a', sleeved: true);
    await show([], cards: [sleeved]);
    expect(find.text('Wanted · Sleeved'), findsOneWidget);
    await tester.tap(tile);
    await tester.pump();
    expect(find.text('Pick a card below'), findsOneWidget, reason: 'only a sleeved one');

    await show([], cards: [sleeved, copy('b')]);
    expect(find.text('Wanted'), findsOneWidget);
    await tester.tap(tile);
    await tester.pump();
    expect(find.text('Pick a card below'), findsNothing, reason: 'its duplicate');

    await show([up('b')], cards: [sleeved, copy('b')]);
    expect(find.text('Wanted · Up for trade'), findsOneWidget);
  });

  testWidgets('a wanted card you only have sleeved is missing from the army', (tester) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(drawing: true);
    final call = (await game.tradingPostCards()).calls.firstWhere((c) => !c.owned);
    final wanted = call.wanted.first.card;
    final day = (await game.cardAlbum()).firstWhere((e) => e.id == wanted.id).day;
    await game.mockupCompleteDay(day);
    await game.sleeveDay(day);
    Future<void> show() async {
      await tester.pumpWidget(
        MaterialApp(
          home: CallToArmsScreen(
            key: UniqueKey(),
            controller: game,
            call: call,
            cards: (await game.tradingPostCards()).cards,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // A duplicate goes, so without one.
    final free = (await game.trades()).cards.where((c) => c.card.id == wanted.id && !c.sleeved);
    expect(free, isEmpty);
    await show();
    expect(find.text('Missing ${wanted.title}? Put up a trade for it'), findsOneWidget);
    await tester.tap(find.text('Missing ${wanted.title}? Put up a trade for it'));
    await tester.pumpAndSettle();
    expect(find.byType(TradeOfferScreen), findsOneWidget, reason: 'for a duplicate');

    // The mockup's army brings one.
    await game.mockupArmy(call);
    await show();
    expect(find.text('Missing ${wanted.title}? Put up a trade for it'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a wanted card up for trade is in the army, saying its trade is cancelled", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await _tradingGame(drawing: true);
    final call = (await game.tradingPostCards()).calls.firstWhere((c) => !c.owned);
    // One copy of each wanted card at least.
    await game.mockupArmy(call);
    final id = call.wanted.first.card.id;
    final album = await game.cardAlbum();
    for (final card in (await game.trades()).cards.where((c) => c.card.id == id).toList()) {
      final board = await game.offerTrade(
        card,
        // Nobody has it, so it stays open.
        album.lastWhere((e) => e.kind == AlbumKind.card && e.id != id && !e.owned),
      );
      expect(board.upForTrade, contains(card.id));
    }
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(
          controller: game,
          call: call,
          cards: (await game.tradingPostCards()).cards,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final still = (await game.trades()).upForTrade;
    expect(still, isNotEmpty, reason: 'no friend took it');
    expect(find.textContaining('Wanted · '), findsNWidgets(call.wanted.length));
    expect(
      find.text(
        '${call.wanted.first.card.title} is up for trade: sending the army cancels that trade.',
      ),
      findsOneWidget,
    );
  });
}

class _NoAdmin extends MockGameSession {
  _NoAdmin() : super(seed: 1, launchDate: firstMonday);

  @override
  bool get canManageServers => false;
}
