import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/screens/album_detail_screen.dart';
import 'package:frontend/game/screens/army_fight_screen.dart';
import 'package:frontend/game/screens/call_to_arms_screen.dart';
import 'package:frontend/game/screens/cards_screen.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/screens/pack_reveal_screen.dart';
import 'package:frontend/game/screens/trade_offer_screen.dart';
import 'package:frontend/game/screens/trades_screen.dart';
import 'package:frontend/game/screens/trading_post_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/widgets/tutorial_dialog.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/army_card_tile.dart';
import 'package:frontend/game/widgets/booster_pack.dart';
import 'package:frontend/game/widgets/corner_badge.dart';
import 'package:frontend/game/widgets/gacha_box.dart';
import 'package:frontend/game/widgets/hub_tile.dart';
import 'package:frontend/game/widgets/collectible_card.dart';
import 'package:frontend/game/widgets/trading_card_tile.dart';

import 'package:frontend/mockup/mock_game_session.dart';
import 'package:frontend/theme/palette.dart';

import '../helpers.dart';

void main() {
  test('without a pack, the Trading Post tells when the next one comes', () {
    expect(
      TradingPostScreen.noPacksText(cardsCame: true, firstCardsOn: 'Monday, 2 November'),
      'Opened. Come back tomorrow for the next one.',
    );
    expect(
      TradingPostScreen.noPacksText(cardsCame: false, firstCardsOn: 'Monday, 2 November'),
      'No cards have reached the Trading Post yet: the first ones come on Monday, 2 November.',
    );
    expect(
      TradingPostScreen.noPacksText(cardsCame: false),
      'No cards have reached the Trading Post yet.',
      reason: "their world isn't there yet",
    );
  });

  test('a card is a dud, an enemy or a boss by its type', () {
    expect(
      [for (final role in CardRole.values) CardRarity.ofRole(role)],
      [CardRarity.boss, CardRarity.enemy, CardRarity.dud],
    );
    expect(CardRarity.values, [
      CardRarity.dud,
      CardRarity.enemy,
      CardRarity.boss,
    ], reason: 'rarest last');
    expect(
      [for (final r in CardRarity.values) CardFrame.of(r)],
      [CardFrame.dud, CardFrame.enemy, CardFrame.boss],
    );
    expect(
      [for (final r in CardRarity.values) CardFrame.of(r).pattern],
      [CardPattern.dots, CardPattern.chevrons, CardPattern.scales],
      reason: 'a pattern by type',
    );
  });

  test("a card's star marker is black, silver, gold or orange silver by its stars", () {
    expect(
      [
        for (final stars in [3, 5, 6, 9, 10, 14, 15, 16]) StarBand.of(stars),
      ],
      [
        StarBand.black,
        StarBand.black,
        StarBand.silver,
        StarBand.silver,
        StarBand.gold,
        StarBand.gold,
        StarBand.orange,
        StarBand.orange,
      ],
    );
  });

  test('in the mockup, every campaign stage leaves a dud, so duds show up in packs', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 29, drawing: true);
    final worlds = await game.campaignWorlds();
    final cards = (await game.cardAlbum()).where((e) => e.kind == AlbumKind.card).toList();
    for (final world in worlds) {
      final fought = {
        for (final stage in world.stages)
          for (final fight in stage.fights)
            for (final foe in fight.foes) foe.card.id,
      };
      for (final stage in world.stages) {
        expect(
          stage.gallery.where((c) => !fought.contains(c.card.id)),
          isNotEmpty,
          reason: 'week ${world.week}, ${stage.theme.label}',
        );
      }
      expect(
        cards.where((e) => e.week == world.week && e.role == CardRole.dud),
        hasLength(world.stages.length),
        reason: 'a dud card per stage',
      );
    }
  });

  test('speed mode has no Trading Post', () async {
    final game = await launchedGame(speed: true, day: 2);
    expect(game.tradingPost, isNull);
    expect(Unavailable.tradingPost(game), 'Speed mode has no Trading Post.');
  });

  testWidgets(
    "every player gets the Trading Post and its calls to arms, and the first call's intro",
    (tester) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(create: _NoAdmin.new, launchDate: firstMonday, day: 22);
      for (final key in [Tutorial.welcome, Tutorial.tradingPost].map((t) => t.key)) {
        await game.markTutorialSeen(key);
      }
      expect(game.tradingPost?.packReady, isTrue);
      await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
      await tester.pumpAndSettle();
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.help_outline_rounded))
          .onPressed!();
      await tester.pumpAndSettle();
      for (final intro in [Tutorial.tradingPost, Tutorial.trading, Tutorial.callsToArms]) {
        expect(find.text(intro.title), findsOneWidget, reason: 'under How to play');
      }

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: TradingPostScreen(controller: game),
        ),
      );
      await tester.pumpAndSettle();
      final calls = (await game.tradingPostCards()).calls;
      expect(calls, isNotEmpty, reason: 'for everyone');
      expect(find.text('Coming soon'), findsNothing);
      final title = "${calls.first.hero.subject}'s ${calls.first.hero.title}";
      await tester.scrollUntilVisible(
        find.text(title),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.byType(TutorialDialog), findsOneWidget, reason: 'the first call shows its intro');
      expect(find.text(Tutorial.callsToArms.pages.first.title), findsOneWidget);
      expect(game.tutorialsSeen, contains(Tutorial.callsToArms.key));
      Navigator.of(tester.element(find.byType(TutorialDialog))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(CallToArmsScreen), findsOneWidget, reason: 'then the call');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('and Cards under Heroes', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(create: _NoAdmin.new, day: 22);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    expect(find.text('Cards'), findsOneWidget);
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
    await tester.scrollUntilVisible(
      find.text('Trading Post'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.getTopLeft(find.text('Trading Post')).dy,
      greaterThan(tester.getTopLeft(find.text('Campaign')).dy),
      reason: 'below Campaign',
    );
    final tile = tester.widget<HubTile>(find.widgetWithText(HubTile, 'Trading Post'));
    expect(tile.onTap, isNull, reason: 'closed');
    expect(tile.unavailable, contains('opens on Monday, 26 October'));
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

    expect(game.tradingPost?.packWeek, 7, reason: 'week 0, the newest (and only) one');

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('None yet'), findsOneWidget);
    expect(find.text(TradingPostScreen.packWeekText(0)), findsOneWidget);
    await tester.tap(find.text('Open pack'));
    // It's ripped open full screen, printed with its rate up's week.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PackRevealScreen), findsOneWidget);
    expect(
      find.byType(TradingCardTile),
      findsNothing,
      reason: "the cards don't show behind it before it's ripped open",
    );
    expect(tester.widget<BoosterPack>(find.byType(BoosterPack)).week, 0);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(PackRevealScreen),
        matching: find.byType(CollectibleCardTile),
      ),
      findsNWidgets(TradingPost.packSize),
    );
    // Your first pack: each challenger's first card is new.
    final opened = tester.widget<PackRevealScreen>(find.byType(PackRevealScreen)).cards;
    expect(
      find.byType(NewCardBadge),
      findsNWidgets({for (final card in opened) card.card.id}.length),
    );
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(PackRevealScreen), findsNothing);
    expect(find.byType(TradingCardTile), findsNWidgets(TradingPost.packSize));
    expect(find.text('Open pack'), findsNothing, reason: 'once a day');
    expect(find.text('${TradingPost.packSize} cards'), findsOneWidget);
    expect(game.tradingPost?.packReady, isFalse);
    expect(tester.takeException(), isNull);

    final cards = await game.tradingPostCards();
    for (final card in cards.cards) {
      expect(card.week, 7, reason: "week 0's challengers, the only ones that reached it");
      expect(card.rarity, CardRarity.ofRole(card.role));
    }
  });

  testWidgets("a stage's three medals give a pack of its world's cards", (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 15, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    await game.campaignWorlds();
    game.earnAllMedals(7, 1);
    expect(game.tradingPost?.packs, 0, reason: "not before its world's cards reach it");
    while (game.day < 22) {
      if (game.promptToDraw != null) await game.submitChallenger(doodle);
      await game.advanceDay();
    }
    expect(game.tradingPost?.packs, 2, reason: "the day's, then the medal pack");
    expect(game.tradingPost?.medalPacks, 1);
    expect(game.tradingPost?.packWeeks, [7, 7]);

    await game.openCardPack();
    expect(
      (await game.tradingPostCards()).cards.map((c) => c.id),
      everyElement(startsWith('card-22')),
    );
    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('A medal pack'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+[dh]$')), findsNothing, reason: 'it waits on');
    expect(
      find.textContaining('all three medals of a campaign stage, one pack per stage'),
      findsOneWidget,
    );
    await tester.tap(find.text('Open pack'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final cards = (await game.tradingPostCards()).cards;
    expect(cards, hasLength(2 * TradingPost.packSize));
    expect(cards.take(TradingPost.packSize).map((c) => c.week), everyElement(7));
    expect(game.tradingPost?.packs, 0);
    expect(game.openCardPack, throwsStateError, reason: 'opened once');
    expect(tester.takeException(), isNull);
  });

  testWidgets("the campaign's week's cards come with its world, its calls to arms a week later", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    expect(game.tradingPost?.packWeek, 7, reason: 'the daily packs stay behind');
    expect((game.tradingPost?.nextCallsWeek, game.tradingPost?.nextCallsOn), (14, 29));
    expect({for (final c in (await game.tradingPostCards()).calls) c.week}, {7});

    // Week 1's world opened today: its medal pack holds its cards.
    game.earnAllMedals(14, 1);
    await game.openCardPack();
    final opened = (await game.openCardPack()).opened;
    expect(opened.map((c) => c.week), everyElement(14));
    final album = {
      for (final e in await game.cardAlbum())
        if (e.kind == AlbumKind.card) e.card?.id: e,
    };
    expect(opened.map((c) => album[c.card.id]?.week), everyElement(14), reason: 'in the album');

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(TradingPostScreen.nextCallsText(1, 'Monday, 2 November')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(TradingPostScreen.nextCallsText(1, 'Monday, 2 November')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('packs wait 5 days, the oldest opening first', (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 25, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    expect(game.tradingPost?.packs, 4, reason: 'days 22 to 25');
    expect(game.tradingPost?.nextPackWeek, 7);

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(find.text('4 packs waiting'), findsOneWidget);
    expect(find.byType(BoosterPack), findsNWidgets(4), reason: 'one for each');
    expect(
      find.textContaining(RegExp(r'^\d+[dh]$')),
      findsNWidgets(4),
      reason: 'each with its time left',
    );
    expect(
      find.descendant(of: find.byType(CornerBadge), matching: find.byIcon(Icons.schedule_rounded)),
      findsNWidgets(4),
      reason: 'with a clock, in a bubble',
    );
    await tester.tap(find.text('Open pack'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Skip'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('3 packs waiting'), findsOneWidget);
    expect(find.text('Open pack'), findsOneWidget, reason: 'the next one is ready');
    expect(
      (await game.tradingPostCards()).cards.map((c) => c.day).toSet(),
      {22},
      reason: 'the oldest, dated its day',
    );

    for (var i = 0; i < 3; i++) {
      await game.openCardPack();
    }
    await tester.pumpAndSettle();
    expect(game.tradingPost?.packs, 0);
    expect(find.text("Today's pack"), findsOneWidget);
    expect(find.text('Opened. Come back tomorrow for the next one.'), findsOneWidget);
    expect(game.openCardPack, throwsStateError);

    while (game.day < 31) {
      if (game.promptToDraw != null) await game.submitChallenger(doodle);
      await game.advanceDay();
    }
    expect(
      game.tradingPost?.packs,
      TradingPost.packsKept,
      reason: "days 27 to 31: day 26's is gone",
    );
    expect(game.tradingPost?.packWeeks, [
      7,
      7,
      14,
      14,
      14,
    ], reason: "week 1's cards came on day 29");
    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    expect(
      [for (final pack in tester.widgetList<BoosterPack>(find.byType(BoosterPack))) pack.week],
      [0, 0, 1, 1, 1],
      reason: "each in its own day's rate-up week's colours",
    );
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Trading Post'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<HubTile>(find.widgetWithText(HubTile, 'Trading Post')).badge,
      TradingPost.packsKept,
    );
  });

  test("a waiting pack's time left: whole days, then hours in its last", () {
    final now = DateTime.utc(2026, 12, 20, 17);
    Duration left(int index, int dailyPacks, {DateTime? dayEndsAt}) =>
        TradingPostScreen.packTimeLeft(
          index: index,
          dailyPacks: dailyPacks,
          now: now,
          dayEndsAt: dayEndsAt,
        );
    // Today's pack, alone: today and the next 4 days.
    expect(left(0, 1), const Duration(days: 4, hours: 7));
    expect(TradingPostScreen.packTimeLeftText(left(0, 1)), '4d');
    // The oldest of 5 goes at midnight UTC.
    expect(left(0, 5), const Duration(hours: 7));
    expect(TradingPostScreen.packTimeLeftText(left(0, 5)), '7h');
    expect(TradingPostScreen.packTimeLeftText(left(4, 5)), '4d');
    expect(TradingPostScreen.packTimeLeftText(left(1, 3)), '3d');
    expect(left(0, 5, dayEndsAt: now.add(const Duration(hours: 2))), const Duration(hours: 2));
    expect(TradingPostScreen.packTimeLeftText(const Duration(minutes: 20)), '1h');
    expect(TradingPostScreen.packTimeLeftTooltip(left(0, 1)), 'Expires in 4 days');
    expect(TradingPostScreen.packTimeLeftTooltip(left(0, 5)), 'Expires in 7 hours');
  });

  test("a pack's new cards: the first of a challenger you had none of", () {
    TradingCard card(String id, String hero) => TradingCard(
      id: id,
      card: CharacterCard(
        id: hero,
        subject: hero,
        title: 'Title',
        rarity: Rarity.basic,
        prompt: 'Prompt',
        artist: 'Alex',
        sketch: doodle,
      ),
      week: 7,
      day: 22,
      role: CardRole.enemy,
      stars: 3,
      rarity: CardRarity.dud,
      theme: DailyTheme.values.first,
      season: 1,
      number: 1,
    );
    final opened = [card('a', 'Sam'), card('b', 'Kim'), card('c', 'Kim'), card('d', 'Jo')];
    final cards = TradingPostCards(
      status: const TradingPostStatus(opensOn: 22, open: true),
      cards: [...opened, card('old', 'Jo')],
      opened: opened,
    );
    expect(cards.newlyOpened, {'a', 'b'}, reason: "Kim's second card isn't, and you had Jo's");
    expect(
      const TradingPostCards(
        status: TradingPostStatus(opensOn: 22, open: true),
        cards: [],
      ).newlyOpened,
      isEmpty,
    );
  });

  test("a pack holds the newest world's cards only, the more stars the rarer", () {
    // (week, stars, n)
    final cards = [
      for (final week in [7, 14]) ...List.generate(10, (i) => (week, 3, i)),
      (21, 3, 0),
      (21, 3, 1),
      (21, 6, 2),
      (21, 12, 3),
    ];
    final rng = Random(546);
    final packs = [
      for (var i = 0; i < 3000; i++) TradingPost.drawPack(cards, (c) => c.$1, (c) => c.$2, rng),
    ];
    expect(packs.every((p) => p.length == TradingPost.packSize), isTrue);
    final drawn = packs.expand((p) => p).toList();
    expect(drawn.every((c) => c.$1 == 21), isTrue, reason: 'only the newest world');
    // Weights 1/3, 1/3, 1/6 and 1/12, out of 11/12.
    double share(int stars) => drawn.where((c) => c.$2 == stars).length / drawn.length;
    expect(share(3), closeTo(8 / 11, 0.02));
    expect(share(6), closeTo(2 / 11, 0.02));
    expect(share(12), closeTo(1 / 11, 0.02), reason: 'a quarter as likely as a 3 star one');
    expect(TradingPost.cardWeight(4), 0.25);
    expect(TradingPost.cardWeight(0), 1, reason: 'never divides by zero');
  });

  test('the album numbers every card, crowned hero and setup drawing by season', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await game.openCardPack();
    final cards = (await game.tradingPostCards()).cards;
    final album = await game.cardAlbum();

    final starters = album.where((e) => e.season == 0).toList();
    final season = album.where((e) => e.season == 1).toList();
    expect(album, [...starters, ...season], reason: 'season 0 first');
    expect(starters.map((e) => e.kind).toSet(), {AlbumKind.starter});
    expect([for (final e in starters) e.number], [for (var n = 1; n <= starters.length; n++) n]);
    expect(
      [for (final e in season) e.number],
      [for (var n = 1; n <= season.length; n++) n],
      reason: 'no gaps',
    );
    expect(season.first.label, '#1-1');

    expect(
      season.where((e) => e.kind == AlbumKind.card),
      hasLength(game.cardsOut.length),
      reason: "the packs' weeks and the campaign's, whose cards only medal packs hold",
    );
    expect(game.cardsOut.length, greaterThan(game.cardPool.length));
    expect(
      season.where((e) => e.kind == AlbumKind.hero),
      isNotEmpty,
      reason: "week 0's crowned heroes",
    );
    expect({for (final e in season) e.week}, {7, 14}, reason: "week 1's with its world");
    for (final e in season) {
      expect(e.card == null, !e.owned, reason: 'a blank until you have it');
    }
    final days = [for (final e in season) e.day];
    expect(days, [...days]..sort(), reason: 'day by day');
    for (final day in days.toSet()) {
      final kinds = [
        for (final e in season)
          if (e.day == day) e.kind,
      ];
      expect(
        kinds,
        [...kinds]..sort((a, b) => (a == AlbumKind.hero ? 1 : 0) - (b == AlbumKind.hero ? 1 : 0)),
        reason: 'the crowned heroes last',
      );
    }
    // Your cards, each once with its copies.
    final held = season.where((e) => e.kind == AlbumKind.card && e.owned).toList();
    expect({for (final e in held) e.card!.id}, {for (final c in cards) c.card.id});
    expect(
      held.fold(0, (sum, e) => sum + e.copies),
      TradingPost.packSize,
      reason: 'every copy counted',
    );
    expect(starters.where((e) => e.owned), isNotEmpty, reason: 'your setup drawings');

    final grouped = AlbumDay.group(album);
    expect(grouped.last.season, 0, reason: 'the newest first');
    expect(AlbumDay.group(album, newestFirst: false).first.season, 0);
    expect(grouped.expand((d) => d.entries), hasLength(album.length));
  });

  testWidgets(
    'the album under Heroes, Cards: yours drawn, the others blanks, newest first or oldest',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      await game.openCardPack();
      final album = await game.cardAlbum();

      await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
      await tester.pump();
      tester.widget<HubTile>(find.widgetWithText(HubTile, 'Cards')).onTap!();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CardsScreen), findsOneWidget);
      expect(
        find.textContaining('Collected ${album.where((e) => e.owned).length} of ${album.length}'),
        findsOneWidget,
      );
      final newest = AlbumDay.group(album).first;
      expect(
        find.textContaining('Season 1 · Week ${game.weekOf(newest.week)} · Day ${newest.day}'),
        findsOneWidget,
      );
      final top = tester.getTopLeft(find.textContaining('Day ${newest.day}')).dy;
      final held = album.where((e) => e.kind == AlbumKind.card && e.owned).length;
      final blank = album.firstWhere((e) => !e.owned);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Newest first'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Season 0 · Setup drawings')).dy,
        top,
        reason: 'the oldest first, in the newest day\'s place',
      );
      expect(find.byTooltip('Oldest first'), findsOneWidget);
      expect(find.byType(AlbumTile), findsWidgets);
      var cards = 0;
      final scrollable = find.byType(Scrollable).first;
      final seen = <String>{};
      var blankShown = false;
      for (var i = 0; i < 60; i++) {
        blankShown |= find.text(blank.title).evaluate().isNotEmpty;
        for (final tile in tester.widgetList<CollectibleCardTile>(
          find.byType(CollectibleCardTile),
        )) {
          if (tile.face.tradeable && seen.add(tile.face.number)) cards++;
        }
        await tester.drag(scrollable, const Offset(0, -600));
        await tester.pump();
      }
      expect(cards, held, reason: 'your cards with their drawing');
      expect(blankShown, isTrue, reason: 'a blank shows its name');
      expect(tester.takeException(), isNull);
    },
  );

  test("a card carries its number in the album and its stars by where they come from", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final opened = (await game.openCardPack()).opened;
    final album = {
      for (final e in await game.cardAlbum())
        if (e.kind == AlbumKind.card && e.card != null) e.card!.id: e,
    };
    for (final card in opened) {
      final entry = album[card.card.id]!;
      expect(card.label, entry.label);
      expect(card.starParts, entry.starParts);
      expect(card.starParts.total, card.stars);
    }
  });

  testWidgets(
    "a card prints its name, type and theme, stars, number, artist and week, and tilts as you point",
    (tester) async {
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      final card = (await game.openCardPack()).opened.first;
      final face = CardFace.ofCard(card, week: 0);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 380,
              child: TiltingCard(
                frame: face.frame,
                child: CollectibleCard(face: face),
              ),
            ),
          ),
        ),
      );
      expect(find.text(card.card.subject), findsOneWidget);
      expect(find.text('${card.role.label} — ${card.theme.label}'), findsOneWidget);
      expect(find.text('Tradeable'), findsOneWidget);
      expect(find.text('${card.stars}'), findsOneWidget, reason: 'its total');
      expect(
        find.byIcon(Icons.star_rounded),
        findsNWidgets(card.stars + 1),
        reason: 'each star, and the total',
      );
      expect(find.text(card.label), findsOneWidget);
      expect(find.text(card.card.artist), findsOneWidget);
      expect(find.byIcon(Icons.brush_rounded), findsOneWidget, reason: 'its artist, by a brush');
      expect(find.text('Week 0'), findsOneWidget);

      TiltingCardState state() => tester.state<TiltingCardState>(find.byType(TiltingCard));
      final box = tester.getRect(find.byType(TiltingCard));
      final gesture = await tester.startGesture(box.topRight + const Offset(-10, 10));
      await tester.pump(const Duration(milliseconds: 100));
      expect(state().active, isTrue);
      expect(state().tilt.dx, greaterThan(0.8), reason: 'turned toward the right');
      expect(state().tilt.dy, lessThan(-0.8), reason: 'and the top');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        (state().active, state().tilt),
        (false, Offset.zero),
        reason: 'flat again once let go',
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    "a crowned hero's or setup drawing's card has its rarity's frame, doesn't trade and shows its rarity's stars",
    () async {
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      final starter = (await game.cardAlbum()).firstWhere(
        (e) => e.kind == AlbumKind.starter && e.opens,
      );
      final face = CardFace.ofEntry(starter, starter.card!, week: 0);
      expect(
        (face.frame, face.tradeable, face.theme, face.week),
        (CardFrame.ofRarity(starter.rarity!), false, 'Setup drawing', null),
      );
      expect(
        [for (final r in Rarity.values) CardFrame.ofRarity(r)],
        [CardFrame.basic, CardFrame.adventurer, CardFrame.hero, CardFrame.legend],
        reason: 'grey, green, purple, yellow',
      );
      expect([for (final r in CardRarity.values) CardFrame.of(r).tradeable], everyElement(isTrue));
      expect(face.stars, starter.rarity!.stars);
      expect(face.starColors, everyElement(AppPalette.star));
      expect(face.band, isNull, reason: 'not a card');
      expect(
        [for (final r in Rarity.values) CardFrame.ofRarity(r).pattern],
        everyElement(CardPattern.sparkles),
        reason: 'the same pattern on every hero and setup drawing, in its colours',
      );
    },
  );

  test("the album's cards you have carry their details, the others none", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await game.openCardPack();
    final album = await game.cardAlbum();
    final held = album.where((e) => e.kind == AlbumKind.card && e.owned).toList();
    expect(held, isNotEmpty);
    for (final e in held) {
      expect(e.starParts?.total, e.stars, reason: 'its stars by where they come from');
      expect(e.promptAuthor, isNotNull);
      expect(e.arena, isNotNull, reason: "its week's Arena");
      expect(e.arenaMine == null, e.own, reason: 'you never vote on yours');
      expect(e.opens, isTrue);
    }
    for (final e in album.where((e) => !e.owned)) {
      expect(
        (e.opens, e.starParts, e.arena, e.promptAuthor),
        (false, null, null, null),
        reason: 'a blank',
      );
    }
  });

  testWidgets(
    "tapping a card you have shows all its details; arrows, keys and swipes step through them",
    (tester) async {
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      await game.openCardPack();
      final album = await game.cardAlbum();
      final opens = [
        for (final day in AlbumDay.group(album))
          for (final e in day.entries)
            if (e.opens) e,
      ];
      expect(opens.length, greaterThan(2));

      await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final first = opens.first;
      final tile = find.byWidgetPredicate((w) => w is AlbumTile && w.entry.label == first.label);
      await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(AlbumDetailScreen), findsOneWidget);
      expect(find.textContaining('${first.label} · '), findsWidgets);
      expect(find.text('1 / ${opens.length}'), findsOneWidget);
      if (first.kind == AlbumKind.card) {
        expect(first.cardRarity!.label, first.role!.label, reason: 'its rarity is its type');
        expect(find.text(first.cardRarity!.label), findsOneWidget, reason: 'its rarity');
        expect(find.text(AlbumDetails.starsText(first)!), findsOneWidget, reason: 'its stars');
        expect(find.text(AlbumDetails.arenaText(first)), findsOneWidget);
      }
      for (final gone in [
        'Stars in its world',
        'Beats an average drawing',
        'Rating',
        'Matchups',
        'Opponents',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(tester.takeException(), isNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('2 / ${opens.length}'), findsOneWidget, reason: 'the → key');
      await tester.tap(find.byTooltip('Next card'));
      await tester.pumpAndSettle();
      expect(find.text('3 / ${opens.length}'), findsOneWidget, reason: 'the arrow');
      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('2 / ${opens.length}'), findsOneWidget, reason: 'a swipe');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('1 / ${opens.length}'), findsOneWidget, reason: 'the ← key');
      expect(tester.takeException(), isNull);

      expect(
        find.byType(TiltingCard),
        findsNothing,
        reason: "here it doesn't tilt: it would fight the scrolling",
      );
      await tester.tap(find.byType(CollectibleCard).hitTestable().first);
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenCard), findsOneWidget);
      expect(find.byType(TiltingCard), findsOneWidget, reason: 'alone, it tilts');
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenCard), findsNothing);
    },
  );

  test('a filtered day still completes and sleeves by all its cards', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final album = await game.cardAlbum();
    final whole = AlbumDay.group(album).firstWhere(
      (d) => d.season > 0 && !d.complete && d.entries.map((e) => e.artist).toSet().length > 1,
    );
    final artist = whole.entries.first.artist;
    final filter = AlbumFilter(artist: artist);
    final day = AlbumDay.group(album, filter: filter).firstWhere((d) => d.day == whole.day);
    expect(day.shown, isNotEmpty);
    expect(day.shown.length, lessThan(day.entries.length));
    expect(day.shown.every((e) => e.artist == artist), isTrue);
    expect(day.entries, whole.entries);
    expect(day.complete, isFalse);

    await game.mockupCompleteDay(whole.day);
    final after = AlbumDay.group(
      await game.cardAlbum(),
      filter: filter,
    ).firstWhere((d) => d.day == whole.day);
    expect(after.sleevable, isTrue);
  });

  testWidgets('the album filters by who a card portrays and who drew it, and its details step '
      'through the matching ones only', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    for (final day in AlbumDay.group(await game.cardAlbum()).where((d) => d.season > 0)) {
      await game.mockupCompleteDay(day.day);
    }
    final album = await game.cardAlbum();
    List<AlbumEntry> of(AlbumFilter filter) => [
      for (final day in AlbumDay.group(album, filter: filter)) ...day.shown,
    ];
    // An artist with several cards you have, and one of the players they drew.
    final artist = game.server.players
        .map((p) => p.name)
        .firstWhere((name) => of(AlbumFilter(artist: name)).where((e) => e.opens).length > 2);
    final byArtist = of(AlbumFilter(artist: artist));
    final subject = byArtist.first.subject!;
    final both = of(AlbumFilter(subject: subject, artist: artist));
    expect(both.length, lessThan(byArtist.length));
    expect(byArtist.length, lessThan(album.length));

    Finder choice(String filter, String name) => find.descendant(
      of: find.byKey(ValueKey('filter-$filter')),
      matching: find.byWidgetPredicate(
        (w) => w is ChoiceChip && [name, '$name (you)'].contains((w.label as Text).data),
      ),
    );
    Finder collected(List<AlbumEntry> entries) => find.textContaining(
      'Collected ${entries.where((e) => e.owned).length} of ${entries.length} ·',
    );

    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(collected(album), findsOneWidget, reason: 'starts without a filter');

    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(choice('artist', artist));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(collected(byArtist), findsOneWidget);
    expect(find.text('Drawn by $artist'), findsOneWidget);
    expect(
      tester.widgetList<AlbumTile>(find.byType(AlbumTile)).every((t) => t.entry.artist == artist),
      isTrue,
    );

    // The details step through the artist's cards only.
    final opens = byArtist.where((e) => e.opens).toList();
    await tester.tap(find.byKey(ValueKey('album-${opens.first.id}')));
    await tester.pumpAndSettle();
    for (final (index, entry) in opens.indexed) {
      expect(find.text('${index + 1} / ${opens.length}'), findsOneWidget);
      expect(find.text('${entry.label} · ${entry.card!.subject}'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
    }
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(collected(byArtist), findsOneWidget, reason: 'still filtered');

    // Both at once.
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    await tester.tap(choice('subject', subject));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(collected(both), findsOneWidget);

    // A chip removes its filter.
    await tester.tap(find.text('Drawn by $artist'));
    await tester.pumpAndSettle();
    expect(find.text('Drawn by $artist'), findsNothing);
    expect(collected(of(AlbumFilter(subject: subject))), findsOneWidget);
    await tester.tap(find.text('Drawing of $subject'));
    await tester.pumpAndSettle();
    expect(collected(album), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the collected counts and day headers wrap on a phone, and Jump to still lands on its day',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      final day = AlbumDay.group(await game.cardAlbum())[1];
      await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final summary = find.textContaining('Collected ');
      final counts = tester.renderObject<RenderParagraph>(
        find.descendant(of: summary, matching: find.byType(RichText)),
      );
      expect(counts.text.toPlainText(), contains('Season\u00A01:'));
      expect(counts.maxLines, isNull);
      expect(tester.getSize(summary).height, greaterThan(24), reason: 'more than one line');

      final listTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;
      await tester.tap(find.byTooltip('Jump to'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Week ${game.weekOf(day.week)}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Day ${day.day} · ${day.theme!.label}'));
      await tester.pumpAndSettle();
      final header = find.textContaining('· Day ${day.day} ·');
      expect(tester.getSize(header).height, greaterThan(32), reason: 'it wraps too');
      expect(
        tester.getCenter(header).dy,
        moreOrLessEquals(listTop + 16 + tester.getSize(header).height / 2, epsilon: 1),
      );
      // In full, clear of its count.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: header, matching: find.byType(RichText)),
      );
      expect(paragraph.maxLines, isNull);
      final count = find.descendant(
        of: find.ancestor(of: header, matching: find.byType(Row)).first,
        matching: find.text('${day.shown.where((e) => e.owned).length}/${day.shown.length}'),
      );
      expect(
        tester.getTopLeft(count).dx - tester.getTopRight(header).dx,
        greaterThanOrEqualTo(8),
        reason: 'a gap before the count',
      );
      expect(tester.takeException(), isNull);
    },
  );

  group('the album search', () {
    /// Opens the album on a phone, with [picks] to pick a card; every other
    /// day's cards are yours.
    Future<List<AlbumEntry>> openAlbum(WidgetTester tester, {List<AlbumEntry>? picks}) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
      final days = AlbumDay.group(await game.cardAlbum()).where((d) => d.season > 0);
      for (final (index, day) in days.indexed) {
        if (index.isEven) await game.mockupCompleteDay(day.day);
      }
      await tester.pumpWidget(
        MaterialApp(
          home: CardsScreen(
            controller: game,
            onPick: picks == null ? null : (_, entry) async => picks.add(entry),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return game.cardAlbum();
    }

    List<AlbumEntry> of(
      List<AlbumEntry> album, {
      AlbumFilter filter = const AlbumFilter(),
      String search = '',
    }) => [for (final day in AlbumDay.group(album, filter: filter, search: search)) ...day.shown];

    Finder collected(List<AlbumEntry> entries) => find.textContaining(
      'Collected ${entries.where((e) => e.owned).length} of ${entries.length} ·',
    );

    Future<void> search(WidgetTester tester, String text) async {
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('album-search')), text);
      await tester.pumpAndSettle();
    }

    Future<void> filterBy(WidgetTester tester, AlbumFilter filter) async {
      await tester.tap(find.byTooltip('Filter'));
      await tester.pumpAndSettle();
      tester.widget<AlbumFilterSheet>(find.byType(AlbumFilterSheet)).onChanged(filter);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }

    testWidgets('finds cards by title within the filter; the details step beyond them, and '
        'coming back shows the last one in the whole album', (tester) async {
      final album = await openAlbum(tester);
      // A card of an artist with others you have before and after it, whose
      // title others don't all share.
      final (filter, steps, target) = [
        for (final p
            in tester.widget<CardsScreen>(find.byType(CardsScreen)).controller.server.players)
          for (final filter in [AlbumFilter(artist: p.name), AlbumFilter(subject: p.name)])
            if (of(album, filter: filter).where((e) => e.opens).toList() case final steps)
              for (final e in steps.skip(4).take(max(0, steps.length - 6)))
                if (of(album, filter: filter, search: e.title).length <
                    of(album, search: e.title).length)
                  (filter, steps, e),
      ].first;
      final found = of(album, filter: filter, search: target.title);
      expect(found.length, lessThan(steps.length));

      await filterBy(tester, filter);
      await search(tester, '  ${target.title.toUpperCase()} ');
      expect(collected(found), findsOneWidget, reason: 'whatever the case, within the filter');
      expect(
        tester
            .widgetList<AlbumTile>(find.byType(AlbumTile))
            .every((t) => t.entry.title == target.title && filter.matches(t.entry)),
        isTrue,
      );

      final tile = find.byKey(ValueKey('album-${target.id}'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final index = steps.indexWhere((e) => e.id == target.id);
      expect(find.text('${index + 1} / ${steps.length}'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('${index + 2} / ${steps.length}'), findsOneWidget);
      final last = steps[index + 1];
      expect(find.text('${last.label} · ${last.card!.subject}'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('album-search')), findsNothing, reason: 'search over');
      expect(find.byKey(ValueKey('album-${last.id}')).hitTestable(), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 20000));
      await tester.pumpAndSettle();
      expect(collected(of(album, filter: filter)), findsOneWidget, reason: 'still filtered');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card you miss opens a trade; back closes the search', (tester) async {
      final album = await openAlbum(tester);
      final missing = album.firstWhere((e) => e.kind == AlbumKind.card && !e.owned);
      await search(tester, missing.title);
      final tile = tester.widget<AlbumTile>(
        find.byWidgetPredicate((w) => w is AlbumTile && !w.entry.owned).first,
      );
      expect(tile.forTrade, isTrue);
      expect(tile.onTap, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('album-search')), findsNothing);
      expect(collected(album), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says when nothing is found, and clears the filter or the text', (tester) async {
      final album = await openAlbum(tester);
      await search(tester, 'zzzz');
      expect(find.text('No card has “zzzz” in its title.'), findsOneWidget);
      expect(find.text('Clear filter'), findsNothing, reason: 'none is on');
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(collected(album), findsOneWidget);

      final entry = album.last;
      final other = album
          .map((e) => e.artist)
          .nonNulls
          .firstWhere((a) => !album.any((e) => e.artist == a && e.titleMatches(entry.title)));
      await filterBy(tester, AlbumFilter(artist: other));
      await tester.enterText(find.byKey(const ValueKey('album-search')), entry.title);
      await tester.pumpAndSettle();
      expect(find.textContaining('and matches this filter.'), findsOneWidget);
      await tester.tap(find.text('Clear filter'));
      await tester.pumpAndSettle();
      expect(collected(of(album, search: entry.title)), findsOneWidget, reason: 'still searching');
      expect(tester.takeException(), isNull);
    });

    testWidgets('finds the card to pick for a trade', (tester) async {
      final picks = <AlbumEntry>[];
      final album = await openAlbum(tester, picks: picks);
      final wanted = album.lastWhere((e) => e.kind == AlbumKind.card);
      await search(tester, wanted.title);
      final first = of(album, search: wanted.title).firstWhere((e) => e.kind == AlbumKind.card);
      await tester.tap(find.byKey(ValueKey('album-${first.id}')));
      await tester.pumpAndSettle();
      expect(picks.map((e) => e.id), [first.id]);
      expect(find.byType(AlbumDetailScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a filter nothing matches says so, and clears', (tester) async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final album = await game.cardAlbum();
    final names = [for (final p in game.server.players) p.name];
    final (subject, artist) = [
      for (final s in names)
        for (final a in names)
          if (!album.any(AlbumFilter(subject: s, artist: a).matches)) (s, a),
    ].first;
    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Filter'));
    await tester.pumpAndSettle();
    tester
        .widget<AlbumFilterSheet>(find.byType(AlbumFilterSheet))
        .onChanged(AlbumFilter(subject: subject, artist: artist));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('No cards match this filter.'), findsOneWidget);
    await tester.tap(find.text('Clear filter'));
    await tester.pumpAndSettle();
    expect(find.byType(AlbumTile), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a complete day sleeves from the album, once you confirm, for 3 stars', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await game.openCardPack();
    // The newest day, at the top of the album.
    final day = AlbumDay.group(await game.cardAlbum()).first.day;
    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(ValueKey('sleeve-day-$day')), findsNothing, reason: 'not complete');

    // The mockup completes it.
    await tester.tap(find.byKey(ValueKey('mockup-complete-$day')));
    await tester.pumpAndSettle();
    expect(AlbumDay.group(await game.cardAlbum()).first.sleevable, isTrue);
    final stars = game.stars;

    await tester.tap(find.byKey(ValueKey('sleeve-day-$day')));
    await tester.pumpAndSettle();
    expect(find.text('Sleeve day $day?'), findsOneWidget);
    expect(find.textContaining('no longer trade or go in an army'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(game.stars, stars, reason: 'nothing without confirming');

    await tester.tap(find.byKey(ValueKey('sleeve-day-$day')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sleeve-confirm')));
    await tester.pumpAndSettle();
    expect(game.stars, stars + TradingPost.sleeveStars);
    expect(find.textContaining('Day $day sleeved: +3 ★.'), findsOneWidget);
    expect(find.byKey(ValueKey('day-sleeved-$day')), findsOneWidget);
    expect(find.byKey(ValueKey('sleeve-day-$day')), findsNothing, reason: 'once');
    expect(
      find.byKey(const ValueKey('card-sleeve')),
      findsNWidgets(AlbumDay.group(await game.cardAlbum()).first.entries.length),
      reason: 'its cards and crowned heroes in their sleeve',
    );
    expect(tester.takeException(), isNull);

    final album = await game.cardAlbum();
    final sleeved = (await game.trades()).cards.where((c) => c.sleeved).toList();
    expect(sleeved, hasLength(album.where((e) => e.day == day && e.kind == AlbumKind.card).length));
    final wanted = album.firstWhere(
      (e) => e.kind == AlbumKind.card && e.id != sleeved.first.card.id,
    );
    await expectLater(game.offerTrade(sleeved.first, wanted), throwsStateError);
    await expectLater(game.sleeveDay(day), throwsStateError, reason: 'once');
  });

  test('in the mockup, a day takes its crowned heroes too', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final before = AlbumDay.group(
      await game.cardAlbum(),
    ).firstWhere((d) => d.season > 0 && d.heroes.any((h) => !h.owned));
    final unowned = before.heroes.where((h) => !h.owned).toList();
    await expectLater(game.sleeveDay(before.day), throwsStateError, reason: 'not complete');
    await game.mockupCompleteDay(before.day);
    final after = AlbumDay.group(
      await game.cardAlbum(),
    ).firstWhere((d) => d.season > 0 && d.day == before.day);
    expect(after.complete, isTrue);
    final cards = after.cards.toList();
    AlbumDay with_(List<AlbumEntry> entries) =>
        AlbumDay(season: 1, day: after.day, week: after.week, theme: null, entries: entries);
    expect(with_(cards).complete, isTrue, reason: 'every card');
    expect(with_([...cards, ...unowned]).complete, isFalse, reason: 'a crowned hero missing');
    final sleeved = await game.sleeveDay(before.day);
    expect(sleeved.stars, TradingPost.sleeveStars);
    expect(
      sleeved.album.where((e) => e.day == before.day && e.kind == AlbumKind.hero),
      everyElement(predicate<AlbumEntry>((e) => e.sleeved)),
      reason: 'its heroes in their sleeve too',
    );
  });

  test('in the mockup, sleeving withdraws the trade of your only copy', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final album = await game.cardAlbum();
    final day = AlbumDay.group(album).firstWhere((d) => d.season > 0).day;
    await expectLater(game.sleeveDay(day), throwsStateError, reason: 'not complete');
    await game.mockupCompleteDay(day);
    final ids = {
      for (final e in album)
        if (e.day == day && e.kind == AlbumKind.card) e.id,
    };
    final yours = (await game.trades()).cards;
    final mine = yours.firstWhere(
      (c) => ids.contains(c.card.id) && yours.where((o) => o.card.id == c.card.id).length == 1,
    );
    final wanted = album.firstWhere((e) => e.kind == AlbumKind.card && e.id != mine.card.id);
    final offered = await game.offerTrade(mine, wanted);
    final dayOf = AlbumDay.group(await game.cardAlbum()).firstWhere((d) => d.day == day);
    expect(dayOf.tradesWithdrawn(offered), 1, reason: 'your only copy is up');
    final sleeved = await game.sleeveDay(day);
    expect(sleeved.withdrawn, 1);
    expect(
      sleeved.album.where((e) => e.day == day && e.kind == AlbumKind.card && !e.sleeved),
      isEmpty,
    );
  });

  test('a setup drawing shows only who drew it and its rarity', () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final starter = (await game.cardAlbum()).firstWhere(
      (e) => e.kind == AlbumKind.starter && e.opens,
    );
    expect(AlbumDetails.kindText(starter), 'Setup drawing (${starter.rarity!.label})');
  });

  testWidgets('a setup drawing\'s details: who drew it and its rarity, nothing more', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final starter = (await game.cardAlbum()).firstWhere(
      (e) => e.kind == AlbumKind.starter && e.opens,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AlbumDetailScreen(entries: [starter], initial: 0, weekOf: game.weekOf),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Drawn by'), findsOneWidget);
    expect(find.text('Rarity'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget, reason: "it doesn't trade");
    expect(find.text('Type'), findsOneWidget);
    expect(find.text(starter.rarity!.label), findsOneWidget, reason: 'its rarity, Basic included');
    expect(find.text('Prompt by'), findsNothing);
    expect(find.text('Arena'), findsNothing);
    expect(find.text('Not tradeable'), findsOneWidget, reason: 'printed on the card');
  });

  testWidgets('Jump to scrolls to a season, a week or a day; the scrubber drags through the album', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final days = AlbumDay.group(await game.cardAlbum());

    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final listTop = tester.getTopLeft(find.byType(CustomScrollView)).dy;

    // A day in the middle: its header lands at the top.
    final day = days[1];
    await tester.tap(find.byTooltip('Jump to'));
    await tester.pumpAndSettle();
    expect(find.text('Season 1'), findsOneWidget);
    await tester.tap(find.text('Week ${game.weekOf(day.week)}'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Day ${day.day} · ${day.theme!.label}'));
    await tester.pumpAndSettle();
    final header = find.textContaining('Season 1 · Week ${game.weekOf(day.week)} · Day ${day.day}');
    expect(header, findsOneWidget);
    // The header's row is at least 32 high, its text centred in it.
    expect(
      tester.getCenter(header).dy,
      moreOrLessEquals(listTop + 16 + max(32, tester.getSize(header).height) / 2, epsilon: 1),
      reason: 'at the top',
    );

    // Season 0, the last in this order: as far as the list goes.
    await tester.tap(find.byTooltip('Jump to'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Season 0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Setup drawings'));
    await tester.pumpAndSettle();
    expect(find.text('Season 0 · Setup drawings'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The scrubber: dragged to the top, the newest day; a bubble says where.
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final thumb = find.bySemanticsLabel('Drag to scroll through the album');
    final gesture = await tester.startGesture(tester.getCenter(thumb));
    await gesture.moveBy(const Offset(0, -2000));
    await tester.pump();
    expect(scroll.pixels, 0);
    expect(
      find.text(
        'Season 1 · Week ${game.weekOf(days.first.week)} · Day ${days.first.day} · ${days.first.theme!.label.replaceAll(' ', '\u00A0')}',
      ),
      findsNWidgets(2),
      reason: 'the header and the bubble',
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Season 1 · Week ${game.weekOf(days.first.week)} · Day ${days.first.day} · ${days.first.theme!.label.replaceAll(' ', '\u00A0')}',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the scrubber follows the finger one for one', (tester) async {
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    await tester.pumpWidget(MaterialApp(home: CardsScreen(controller: game)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final track = tester.getSize(find.byType(TimelineScrubber)).height;
    final thumb = find.bySemanticsLabel('Drag to scroll through the album');
    final start = tester.getCenter(thumb);

    // Halfway down the track, in small steps like a real drag.
    final half = (track - 48) / 2;
    final gesture = await tester.startGesture(start);
    for (var moved = 0.0; moved < half; moved += 10) {
      await gesture.moveBy(Offset(0, min(10, half - moved)));
      await tester.pump();
    }
    expect(
      scroll.pixels / scroll.maxScrollExtent,
      moreOrLessEquals(0.5, epsilon: 0.02),
      reason: 'halfway through',
    );
    expect(
      tester.getCenter(thumb).dy,
      moreOrLessEquals(start.dy + half, epsilon: 2),
      reason: 'under the finger',
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  test('a card\'s details: rarity and type, and its places always out of how many', () {
    const card = CharacterCard(
      id: 'c',
      subject: 'Sam',
      title: 'Pirate Toad',
      rarity: Rarity.basic,
      prompt: '',
      artist: 'Kim',
      sketch: Sketch.empty,
    );
    AlbumEntry entry({
      AlbumKind kind = AlbumKind.card,
      ArenaStanding? arena,
      ArenaStanding? mine,
      AlbumCrown? crown,
      Rarity? rarity,
    }) => AlbumEntry(
      season: 1,
      number: 14,
      id: card.id,
      kind: kind,
      day: 9,
      week: 7,
      title: card.title,
      copies: 1,
      card: card,
      role: kind == AlbumKind.card ? CardRole.enemy : null,
      cardRarity: kind == AlbumKind.card ? CardRarity.enemy : null,
      stars: kind == AlbumKind.card ? 7 : null,
      rarity: rarity,
      crown: crown,
      arena: arena,
      arenaMine: mine,
      arenaTotal: arena == null ? null : 14,
      arenaMineTotal: mine == null ? null : 12,
    );
    const ranked = ArenaStanding(place: 5, score: 4, matchups: 6);
    const unranked = ArenaStanding(place: 12, score: 1, matchups: 3, qualified: false);

    final silver = entry(arena: ranked, mine: const ArenaStanding(place: 4, score: 2, matchups: 3));
    expect(
      (
        AlbumDetails.kindText(silver),
        AlbumDetails.rarityText(silver),
        AlbumDetails.starsText(silver),
      ),
      ('Enemy card', 'Enemy', '7 ★ · Silver'),
    );
    expect(AlbumDetails.arenaText(silver), 'Place 5 of 14');
    expect(AlbumDetails.yourVotesText(silver), '4 of 12');
    expect(
      AlbumDetails.arenaText(entry(arena: unranked)),
      'Not ranked · 12 of 14 (3 of ${Arena.minMatchups} matchups)',
    );
    expect(AlbumDetails.yourVotesText(entry(arena: ranked)), 'Your drawing');
    expect(
      AlbumDetails.yourVotesText(
        entry(
          arena: ranked,
          mine: const ArenaStanding(place: 9, score: 0, matchups: 0, qualified: false),
        ),
      ),
      'Not voted on',
    );

    final winner = entry(
      kind: AlbumKind.hero,
      crown: AlbumCrown.arena,
      rarity: Rarity.legend,
      arena: const ArenaStanding(place: 1, score: 7, matchups: 8),
    );
    expect(
      (AlbumDetails.rarityText(winner), AlbumDetails.typeText(winner)),
      ('Unavailable', 'Legend'),
    );
    expect(AlbumDetails.arenaText(winner), 'Arena winner (Legend) · 1 of 14');
    final weekly = entry(kind: AlbumKind.hero, crown: AlbumCrown.week, rarity: Rarity.hero);
    expect(
      (AlbumDetails.typeText(weekly), AlbumDetails.arenaText(weekly)),
      ('Hero', 'Not in the Arena: a weekly hero'),
    );
    final starter = entry(kind: AlbumKind.starter, rarity: Rarity.basic);
    expect(
      (AlbumDetails.rarityText(starter), AlbumDetails.typeText(starter)),
      ('Unavailable', 'Basic'),
    );
  });

  test("every call to arms can be answered with the Trading Post's cards", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final calls = (await game.tradingPostCards()).calls;
    expect(calls, isNotEmpty, reason: "week 0's heroes call");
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
          if (!c.owned)
            if (Army.solve(c, yours) case final solved?) (c, solved),
      ];
      if (answerable.isNotEmpty) {
        (call, army) = answerable.first;
        break;
      }
      await game.advanceDay();
    }
    expect(game.collection.where((o) => o.card.id == call.hero.id), isEmpty, reason: 'not yours');

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    final title = "${call.hero.subject}'s ${call.hero.title}";
    await tester.scrollUntilVisible(
      find.text(title),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Calls to arms'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\d orders?')), findsNothing);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(CallToArmsScreen), findsOneWidget);
    expect(find.text("${call.size} cards of the hero's week, one per theme"), findsOneWidget);
    // The wanted cards you have are in it from the start.
    final wanted = {for (final w in call.wanted) w.card.id};
    final cards = (await game.tradingPostCards()).cards;
    final start = army.where((c) => wanted.contains(c.id)).fold(0, (sum, c) => sum + c.stars);
    expect(find.text('$start / ${call.target} ★'), findsOneWidget);
    expect(find.text("You don't have this card"), findsNothing);
    expect(find.textContaining('Wanted · '), findsNWidgets(call.wanted.length));
    // They can't be taken out.
    await tester.tap(find.textContaining('Wanted · ').first);
    await tester.pumpAndSettle();
    expect(find.text("It's in your army: the call can't be answered without it."), findsOneWidget);
    expect(find.text('Remove'), findsNothing);
    Navigator.of(tester.element(find.textContaining("It's in your army"))).pop();
    await tester.pumpAndSettle();
    for (final order in call.orders) {
      expect(find.text(order.kind.label), findsOneWidget);
    }
    FilledButton send() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send the army'));
    expect(send().onPressed, isNull, reason: 'not before every rule is met');

    // The boss slot offers the bosses only, the others every card of a theme
    // not taken, with its count.
    final themes = {for (final w in call.wanted) w.theme.name};
    Finder tileOf(String id) => find.byKey(ValueKey('army-card-$id'), skipOffstage: false);
    final others = [
      for (final card in army)
        if (!wanted.contains(card.id)) card,
    ]..sort((a, b) => (b.role == CardRole.boss ? 1 : 0) - (a.role == CardRole.boss ? 1 : 0));
    for (final (i, card) in others.indexed) {
      await tester.tap(find.text(i == 0 ? 'Boss' : 'Any card').first);
      await tester.pumpAndSettle();
      for (final c in cards) {
        final fits =
            c.week == call.week &&
            !themes.contains(c.theme.name) &&
            (i > 0 || c.role == CardRole.boss);
        expect(tileOf(c.card.id), fits ? findsOneWidget : findsNothing, reason: c.card.title);
      }
      final copies = cards.where((c) => c.card.id == card.id).length;
      final tile = tileOf(card.id);
      expect(find.descendant(of: tile, matching: find.text('×$copies')), findsOneWidget);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      themes.add(card.theme);
    }
    // Tapping a filled slot can take its card out; its slot takes it again.
    final last = cards.firstWhere((c) => c.card.id == others.last.id).card;
    await tester.tap(find.text(last.title).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(send().onPressed, isNull);
    await tester.tap(find.text(others.length == 1 ? 'Boss' : 'Any card').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(tileOf(last.id));
    await tester.pumpAndSettle();
    await tester.tap(tileOf(last.id));
    await tester.pumpAndSettle();
    final stars = army.fold(0, (sum, c) => sum + c.stars);
    expect(find.text('$stars / ${call.target} ★'), findsOneWidget);
    expect(send().onPressed, isNotNull);
    send().onPressed!();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send the army').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // The army beats the hero, who then comes out of its box.
    expect(find.byType(ArmyFightScreen), findsOneWidget);
    await tester.tap(find.text('Skip'));
    for (var i = 0; i < 40 && find.byType(GachaBox).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.widget<GachaBox>(find.byType(GachaBox).first).label, 'CALL TO ARMS');
    await tester.tap(find.text('Skip'));
    await tester.pump();
    expect(find.text(call.hero.subject), findsWidgets);
    await tester.tap(find.text('Tap to continue'));
    await tester.pumpAndSettle();

    expect(find.byType(CallToArmsScreen), findsNothing);
    expect(game.collection.firstWhere((o) => o.card.id == call.hero.id).copies, 1);
    final after = await game.tradingPostCards();
    expect(after.calls.map((c) => c.id), isNot(contains(call.id)), reason: 'answered: gone');
    expect(tester.takeException(), isNull);
  });

  testWidgets('in the mockup, a call to arms can hand you an army to try sending one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    final call = (await game.tradingPostCards()).calls.firstWhere((c) => !c.owned);
    final before = (await game.tradingPostCards()).cards.length;
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(
          controller: game,
          call: call,
          cards: (await game.tradingPostCards()).cards,
        ),
      ),
    );
    FilledButton send() =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send the army'));
    expect(send().onPressed, isNull);

    await tester.tap(find.text('Mockup: hand me an army'));
    await tester.pumpAndSettle();
    expect(send().onPressed, isNotNull, reason: 'picked, every rule met');
    expect((await game.tradingPostCards()).cards.length, before + call.size);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a full army's only boss makes way for another boss only", (tester) async {
    tester.view.physicalSize = const Size(500, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = _OwnCards();
    await launchedGame(create: () => game, day: 22);
    TradingCard card(String id, CardRole role, DailyTheme theme) => TradingCard(
      id: 'card-$id',
      card: CharacterCard(
        id: id,
        subject: 'Sam',
        title: id,
        rarity: Rarity.basic,
        prompt: '',
        artist: 'Kim',
        sketch: doodle,
      ),
      week: 7,
      day: 22,
      role: role,
      stars: 5,
      rarity: CardRarity.values.byName(role.name),
      theme: theme,
      season: 1,
      number: 1,
    );
    final [first, second, third, ...] = DailyTheme.values;
    final cards = [
      card('Boss A', CardRole.boss, first),
      card('Boss B', CardRole.boss, first),
      card('Enemy A', CardRole.enemy, first),
      card('Enemy B', CardRole.enemy, second),
    ];
    game.own = cards;
    final call = CallToArms(
      id: 'call',
      hero: game.collection.first.card,
      heroStars: 2,
      week: 7,
      size: 3,
      target: 10,
      // One you miss: its slot can't take another boss.
      wanted: [
        WantedCard(
          card: card('Missing', CardRole.dud, third).card,
          role: CardRole.dud,
          stars: 5,
          rarity: CardRarity.dud,
          theme: third,
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: cards),
      ),
    );
    await tester.pumpAndSettle();
    Finder tile(String id) => find.byKey(ValueKey('army-card-$id'));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // The boss's empty slot offers bosses only.
    await tap(find.text('Boss'));
    expect(tile('Enemy A'), findsNothing);
    await tap(tile('Boss A'));

    // Another card can take the bosses' theme: a boss then takes its place.
    await tap(find.text('Boss A'));
    await tap(find.text('Remove'));
    await tap(find.text('Any card'));
    await tap(tile('Enemy A'));
    await tap(find.text('Boss'));
    expect(find.textContaining('Replaces Enemy A'), findsNWidgets(2));
    await tap(tile('Boss A'));
    expect(find.text('Enemy A'), findsNothing);
    expect(find.text('Any card'), findsOneWidget, reason: 'its slot is free again');

    // Not when their theme is free.
    await tap(find.text('Boss A'));
    await tap(find.text('Remove'));
    await tap(find.text('Any card'));
    await tap(tile('Enemy B'));
    await tap(find.text('Boss'));
    expect(find.textContaining('Replaces'), findsNothing);
    await tap(tile('Boss A'));
    await tap(find.text('Enemy B'));
    await tap(find.text('Remove'));

    // With a slot free, it can make way: the boss's slot is empty again.
    await tap(find.text('Boss A'));
    expect(find.textContaining("the army's only boss"), findsNothing);
    await tap(tile('Enemy A'));
    expect(find.text('A boss leads it'), findsOneWidget);
    await tap(find.text('Enemy A'));
    await tap(tile('Boss A'));

    await tap(find.text('Any card'));
    await tap(tile('Enemy B'));
    await tap(find.text('Boss A'));
    expect(find.textContaining("the army's only boss"), findsOneWidget);
    expect(tester.widget<ArmyCardTile>(tile('Enemy A')).onTap, isNull, reason: 'greyed out');
    await tap(tile('Boss B'));
    expect(find.text('Boss B'), findsOneWidget);
    expect(find.text('Boss A'), findsNothing);
    // The other cards swap freely.
    await tap(find.text('Enemy B'));
    expect(find.textContaining("the army's only boss"), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('the orders of a call: who counts and why, and what a card brings', () {
    ArmyCard card(String subject, String artist) => ArmyCard(
      id: '$subject $artist',
      theme: 'theme',
      role: CardRole.enemy,
      stars: 3,
      subject: subject,
      artist: artist,
    );
    final samByKim = card('Sam', 'Kim');
    final miaByKim = card('Mia', 'Kim');
    String text(ArmyOrder order) => order.description(heroPlayer: 'Alex', week: 3);

    const rival = ArmyOrder(kind: ArmyOrderKind.rival, players: ['Sam', 'Tom']);
    expect(text(rival), "A portrait of Sam or Tom. They beat Alex in week 3's Arena.");
    expect(rival.tagOf(samByKim, others: const []), 'A rival');
    expect(rival.tagOf(miaByKim, others: const []), isNull);
    expect(rival.progress([samByKim]), isNull);

    const settle = ArmyOrder(kind: ArmyOrderKind.settleTheScore, players: ['Mia']);
    expect(text(settle), "A portrait of Mia. Alex beat them in week 3's Arena.");
    expect(settle.tagOf(miaByKim, others: const []), 'Settle the score');

    const kin = ArmyOrder(kind: ArmyOrderKind.kin, players: ['Kim']);
    expect(kin.tagOf(samByKim, others: const []), isNull, reason: 'drawn by Kim, not of Kim');
    const hand = ArmyOrder(kind: ArmyOrderKind.artistsHand, players: ['Kim']);
    expect(hand.tagOf(samByKim, others: const []), "The artist's hand");

    const faces = ArmyOrder(kind: ArmyOrderKind.manyFaces, count: 2);
    const hands = ArmyOrder(kind: ArmyOrderKind.manyHands, count: 2);
    expect(faces.tagOf(miaByKim, others: [samByKim]), 'New face');
    expect(hands.tagOf(miaByKim, others: [samByKim]), isNull);
    expect(hands.tagOf(card('Mia', 'Tom'), others: [samByKim]), 'New artist');
    expect(faces.progress([samByKim]), '1 of 2 players');
    expect(hands.progress([samByKim, miaByKim]), '1 of 2 artists');
    // Taking the place of the only portrait of Sam brings nothing.
    expect(faces.helpedBy(miaByKim, others: const [], army: [samByKim]), isFalse);
    expect(faces.helpedBy(miaByKim, others: [samByKim], army: [samByKim]), isTrue);
  });

  testWidgets('an order finds the cards that help meet it, yours and to trade for', (tester) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = _OwnCards();
    await launchedGame(create: () => game, day: 22);
    final [first, second, third, fourth, ...] = DailyTheme.values;
    TradingCard card(
      String id,
      DailyTheme theme, {
      String subject = 'Kim',
      CardRole role = CardRole.enemy,
      int stars = 5,
    }) => TradingCard(
      id: 'card-$id',
      card: CharacterCard(
        id: id,
        subject: subject,
        title: id,
        rarity: Rarity.basic,
        prompt: '',
        artist: 'Kim',
        sketch: doodle,
      ),
      week: 7,
      day: 22,
      role: role,
      stars: stars,
      rarity: CardRarity.values.byName(role.name),
      theme: theme,
      season: 1,
      number: 1,
    );
    AlbumEntry entry(TradingCard c, {int copies = 0, int? holders, int week = 7}) => AlbumEntry(
      season: 1,
      number: 1,
      id: c.card.id,
      kind: AlbumKind.card,
      day: 5,
      week: week,
      title: c.card.title,
      subject: c.card.subject,
      artist: c.card.artist,
      theme: c.theme,
      copies: copies,
      holders: holders,
      card: copies > 0 ? c.card : null,
      role: c.role,
      stars: c.stars,
      cardRarity: c.rarity,
    );
    final boss = card('Boss', first, role: CardRole.boss);
    final yourSam = card('Your Sam', second, subject: 'Sam');
    final missing = card('Missing', third, role: CardRole.dud);
    final taken = card('Taken theme', first, subject: 'Sam', stars: 9);
    final weak = card('Weak', fourth, subject: 'Sam', stars: 3);
    final strong = card('Strong', fourth, subject: 'Sam', stars: 7);
    final offered = card('Offered', second, subject: 'Sam', stars: 6);
    final wantedTheme = card('Wanted theme', third, subject: 'Sam');
    final otherWeek = card('Other week', fourth, subject: 'Sam');
    game
      ..own = [boss, yourSam]
      ..album = [
        entry(boss, copies: 1),
        entry(yourSam, copies: 1),
        entry(missing, holders: 1),
        entry(taken, holders: 2),
        entry(weak, holders: 1),
        entry(strong, holders: 0),
        entry(offered, holders: 0),
        entry(wantedTheme, holders: 1),
        entry(otherWeek, holders: 1, week: 14),
      ]
      ..open = [
        Trade(
          id: 'trade',
          owner: game.server.players.firstWhere((p) => !p.isYou),
          mine: false,
          offered: offered,
          wanted: entry(boss, copies: 1),
          status: TradeStatus.open,
          expiresAt: DateTime.now().add(const Duration(hours: 20)),
          canAccept: true,
        ),
      ];
    final call = CallToArms(
      id: 'call',
      hero: game.collection.first.card,
      heroStars: 2,
      week: 7,
      size: 3,
      target: 10,
      wanted: [
        WantedCard(
          card: missing.card,
          role: CardRole.dud,
          stars: 5,
          rarity: CardRarity.dud,
          theme: third,
        ),
      ],
      orders: const [
        ArmyOrder(kind: ArmyOrderKind.manyFaces, count: 2),
        ArmyOrder(kind: ArmyOrderKind.rival, players: ['Sam']),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: game.own),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder find_(String id) => find.byKey(ValueKey('find-card-$id'), skipOffstage: false);
    Finder on(String id, String text) =>
        find.descendant(of: find_(id), matching: find.textContaining(text), skipOffstage: false);
    final findRival = find.byKey(const ValueKey('find-rival'));

    expect(find.text('0 of 2 players'), findsOneWidget);
    // The picker tags the cards with the orders they help.
    await tap(find.text('Boss'));
    final bossTile = find.byKey(const ValueKey('army-card-Boss'));
    expect(find.descendant(of: bossTile, matching: find.text('New face')), findsOneWidget);
    expect(find.descendant(of: bossTile, matching: find.text('A rival')), findsNothing);
    await tap(bossTile);
    expect(find.text('1 of 2 players'), findsOneWidget);

    await tap(findRival);
    expect(find.text('You have (1)'), findsOneWidget);
    expect(find.text('You could trade for (4)'), findsOneWidget);
    for (final id in ['Boss', 'Missing', 'Wanted theme', 'Other week']) {
      expect(find_(id), findsNothing, reason: id);
    }
    expect(on('Weak', '1 player has it'), findsOneWidget);
    expect(on('Strong', 'Nobody has it to trade'), findsOneWidget);
    expect(on('Offered', 'gives it for your Boss'), findsOneWidget);
    expect(on('Offered', 'Nobody has it'), findsNothing, reason: 'that player does');
    expect(on('Taken theme', '2 players have it'), findsOneWidget);
    expect(on('Taken theme', 'Replaces Boss'), findsOneWidget);
    // Free themes first, then the most stars.
    final ids = [
      for (final e in tester.widgetList(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('find-card-'),
          skipOffstage: false,
        ),
      ))
        (e.key! as ValueKey<String>).value.substring('find-card-'.length),
    ];
    expect(ids, ['Your Sam', 'Strong', 'Offered', 'Weak', 'Taken theme']);

    // One to trade for opens the trade for it; one offered, the open trades.
    await tap(find_('Weak'));
    expect(tester.widget<TradeOfferScreen>(find.byType(TradeOfferScreen)).wanted.id, 'Weak');
    Navigator.of(tester.element(find.byType(TradeOfferScreen))).pop();
    await tester.pumpAndSettle();
    await tap(findRival);
    await tap(find_('Offered'));
    expect(find.byType(TradesScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(TradesScreen))).pop();
    await tester.pumpAndSettle();

    // Loaded with the screen, and again after a look at the trades only.
    expect(game.loads, 2);

    // Without trades left, only yours can be tapped: it joins the army.
    game.left = 0;
    await tap(findRival);
    await tap(find_('Offered'));
    Navigator.of(tester.element(find.byType(TradesScreen))).pop();
    await tester.pumpAndSettle();
    await tap(findRival);
    expect(find.text("You've made your 3 trades for today."), findsOneWidget);
    await tap(find_('Weak'));
    expect(find.byType(TradeOfferScreen), findsNothing);
    await tap(find_('Your Sam'));
    expect(find.text("Met by Sam's Your Sam"), findsOneWidget);
    expect(find.text('2 of 2 players'), findsOneWidget);
    expect(find.text('Find cards'), findsNothing, reason: 'every order is met');
    expect(tester.takeException(), isNull);
  });

  testWidgets('finding cards opens at once, the ones to trade for once loaded', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = _OwnCards();
    await launchedGame(create: () => game, day: 22);
    AlbumEntry entry(String id) => AlbumEntry(
      season: 1,
      number: 1,
      id: id,
      kind: AlbumKind.card,
      day: 5,
      week: 7,
      title: id,
      subject: 'Sam',
      artist: 'Kim',
      theme: DailyTheme.values.first,
      copies: 0,
      holders: 1,
      role: CardRole.enemy,
      stars: 5,
      cardRarity: CardRarity.enemy,
    );
    game.album = [entry('Rival')];
    final first = Completer<void>();
    game.wait = first.future;
    final call = CallToArms(
      id: 'call',
      hero: game.collection.first.card,
      heroStars: 2,
      week: 7,
      size: 2,
      target: 10,
      orders: const [
        ArmyOrder(kind: ArmyOrderKind.rival, players: ['Sam']),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: const []),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find cards'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('You have (0)'), findsOneWidget, reason: 'before the rest is loaded');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(game.loads, 1, reason: 'on its way since the screen opened');

    first.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final second = Completer<void>();
    game.wait = second.future;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    second.complete();
    await tester.pumpAndSettle();
    expect(find.text('You could trade for (1)'), findsOneWidget);
    expect(find.text('1 player has it'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("finding cards never takes the boss's slot, nor one too many", (tester) async {
    tester.view.physicalSize = const Size(360, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = _OwnCards();
    await launchedGame(create: () => game, day: 22);
    final [first, second, third, ...] = DailyTheme.values;
    TradingCard card(String id, DailyTheme theme, String subject, CardRole role) => TradingCard(
      id: 'card-$id',
      card: CharacterCard(
        id: id,
        subject: subject,
        title: id,
        rarity: Rarity.basic,
        prompt: '',
        artist: 'Kim',
        sketch: doodle,
      ),
      week: 7,
      day: 22,
      role: role,
      stars: 5,
      rarity: CardRarity.values.byName(role.name),
      theme: theme,
      season: 1,
      number: 1,
    );
    game.own = [
      card('Plain', first, 'Kim', CardRole.enemy),
      card('Boss', second, 'Kim', CardRole.boss),
      card('Rival', third, 'Sam', CardRole.enemy),
    ];
    game.album = [
      for (final c in game.own)
        AlbumEntry(
          season: 1,
          number: 1,
          id: c.card.id,
          kind: AlbumKind.card,
          day: 5,
          week: 7,
          title: c.card.title,
          subject: c.card.subject,
          artist: 'Kim',
          theme: c.theme,
          copies: 1,
          card: c.card,
          role: c.role,
          stars: c.stars,
          cardRarity: c.rarity,
        ),
    ];
    final call = CallToArms(
      id: 'call',
      hero: game.collection.first.card,
      heroStars: 2,
      week: 7,
      size: 2,
      target: 10,
      orders: const [
        ArmyOrder(kind: ArmyOrderKind.rival, players: ['Sam']),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CallToArmsScreen(controller: game, call: call, cards: game.own),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Any card'));
    await tap(find.byKey(const ValueKey('army-card-Plain')));
    await tap(find.text('Find cards'));
    expect(find.textContaining("Would take the boss's slot"), findsOneWidget);
    expect(find.text("No card you're missing helps with this."), findsOneWidget);
    await tap(find.byKey(const ValueKey('find-card-Rival')));
    expect(find.text('You have (1)'), findsOneWidget, reason: "it can't be tapped");
    Navigator.of(tester.element(find.text('You have (1)'))).pop();
    await tester.pumpAndSettle();

    await tap(find.text('Boss'));
    await tap(find.byKey(const ValueKey('army-card-Boss')));
    await tap(find.text('Find cards'));
    expect(find.textContaining('No slot left'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("a hero you have calls you greyed out, with its rules but no army", (tester) async {
    tester.view.physicalSize = const Size(500, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 22, drawing: true);
    for (final key in Tutorial.values.map((t) => t.key)) {
      await game.markTutorialSeen(key);
    }
    final calls = (await game.tradingPostCards()).calls;
    final call = calls.firstWhere((c) => !c.owned);
    game.ownHero(call.hero.id);
    final after = (await game.tradingPostCards()).calls;
    expect(after.firstWhere((c) => c.id == call.id).owned, isTrue);
    expect(after.last.owned, isTrue, reason: 'the heroes you have last');
    await expectLater(game.sendArmy(call, const []), throwsStateError);

    await tester.pumpWidget(MaterialApp(home: TradingPostScreen(controller: game)));
    await tester.pumpAndSettle();
    final title = "${call.hero.subject}'s ${call.hero.title}";
    await tester.scrollUntilVisible(
      find.text(title),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining(TradingPostScreen.ownedText), findsWidgets);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(CallToArmsScreen), findsOneWidget);
    expect(
      find.text("You have this hero already: its call to arms is for players who don't."),
      findsOneWidget,
    );
    expect(find.text("${call.size} cards of the hero's week, one per theme"), findsOneWidget);
    expect(find.text('Send the army'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _NoAdmin extends MockGameSession {
  _NoAdmin() : super(seed: 1, launchDate: firstMonday);

  @override
  bool get canManageServers => false;
}

/// A game whose cards are [own], none up for trade, with [album] and other
/// players' [open] trades.
class _OwnCards extends MockGameSession {
  _OwnCards() : super(seed: 1, launchDate: firstMonday);

  List<TradingCard> own = const [];
  List<AlbumEntry> album = const [];
  List<Trade> open = const [];
  int left = 3;

  /// How often the cards to trade for were loaded, and what the load waits
  /// for.
  int loads = 0;
  Future<void>? wait;

  @override
  Future<List<AlbumEntry>> missingCards(CallToArms call) async {
    loads++;
    await wait;
    return [
      for (final e in album)
        if (e.week == call.week && !e.owned) e,
    ];
  }

  @override
  Future<TradeBoard> trades() async => TradeBoard(tradesLeft: left, trades: open, cards: own);
}
