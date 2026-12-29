import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/season_recap.dart';
import 'package:frontend/game/rules/seasons.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/screens/season_recap_screen.dart';
import 'package:frontend/game/sound.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/card_art.dart';
import 'package:frontend/game/widgets/hub_tile.dart';
import 'package:frontend/game/widgets/ticket_chip.dart';
import 'package:frontend/mockup/bot_artist.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

void main() {
  test("season 1's recap opens on season 2's first day, for good", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 49)
      ..admin = false;
    expect(game.recapSeasons, isEmpty);
    expect(game.seasonStart(2), 50);
    expect(game.seasonStart(1), 1);
    expect(Unavailable.seasonRecap(game), contains("Season 1's recap opens when season 2 starts"));
    await expectLater(game.seasonRecap(1), throwsStateError);
    await game.advanceDay();
    expect(game.day, 50);
    expect(game.recapSeasons, [1]);
    expect(Unavailable.seasonRecap(game), isNull);

    final recap = await game.seasonRecap(1);
    final you = recap.you;
    // The entire server's: yours and the friends'.
    expect(recap.others.length, greaterThan(you.drawings.length));
    expect(recap.serverDrawings, you.drawings.length + recap.others.length);
    // Fought in days 1 to 49: drawn on days -1 to 47.
    expect(you.drawings, isNotEmpty);
    expect(you.drawings.every((c) => c.day <= 47 && c.artist == game.you.name), isTrue);
    expect(you.boostStars, greaterThan(0));
    expect(you.fan, isNotNull);
    expect(you.fan!.player.isYou, isFalse);
    expect(you.boostsGiven, greaterThan(0));
    expect(you.favourite!.player.isYou, isFalse);
    expect(you.favourite!.value, lessThanOrEqualTo(you.boostsGiven));
    expect(you.top, hasLength(3));
    expect(you.top.every((b) => b.stars <= b.possible && b.share <= 1), isTrue);
    // By share, the earliest drawn first on a tie.
    for (final (a, b) in [(you.top[0], you.top[1]), (you.top[1], you.top[2])]) {
      expect(a.share > b.share || (a.share == b.share && a.card.day < b.card.day), isTrue);
    }
    expect(you.bestWin!.yourStars, greaterThan(you.bestWin!.stars));
    expect(you.nemesis!.stars, greaterThan(you.nemesis!.yourStars));
    // The mockup's best win took a win rate extra star, its nemesis was
    // given up.
    expect(you.bestWin!.yourExtraStars, 1);
    expect(you.nemesis!.surrendered, isTrue);
    expect(you.hurrier!.messages, isNotEmpty);
    expect(recap.players, hasLength(game.server.players.length));
    for (final stat in PlayerStatKind.values) {
      expect(recap.championsOf(stat), isNotEmpty, reason: stat.label);
    }
    expect((await game.seasonRecap(1)).you.drawings, you.drawings, reason: 'the same each time');
  });

  test('speed mode has no recap', () async {
    final game = await launchedGame(speed: true);
    expect(game.recapSeasons, isEmpty);
    expect(Unavailable.seasonRecap(game), 'Speed mode has no seasons.');
  });

  testWidgets('the recap is your season as a story, then an overview with the season tables', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 50);
    await game.markTutorialSeen(Tutorial.seasonRecap.key);
    final recap = await game.seasonRecap(1);
    final you = recap.you;

    await _openRecap(tester, game);
    // The story's sparkles never stop: pump past its animations instead.
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
    }

    await tester.pump();
    await settle();
    await settle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Wrapped'), findsOneWidget);

    Future<void> next() async {
      await tester.tapAt(const Offset(300, 400));
      await tester.pump();
      await settle();
      expect(tester.takeException(), isNull, reason: 'fits a phone');
    }

    await next();
    expect(find.text('This season you drew'), findsOneWidget);
    expect(find.text('${you.drawings.length}'), findsOneWidget, reason: 'counted up');

    // The server's page carries on from there: no fade, your cards where they
    // were, and the count goes on from yours.
    List<Rect> yourCards() => [
      for (final card in find.byType(CardboardCard).evaluate())
        tester.getRect(find.byElementPredicate((e) => e == card)),
    ];
    final before = yourCards();
    expect(before, hasLength(you.drawings.length));
    await tester.tapAt(const Offset(300, 400));
    await tester.pump();
    expect(find.text('This season you drew'), findsNothing, reason: 'no fade');
    expect(find.text('While the entire server drew'), findsOneWidget);
    expect(find.text('${you.drawings.length}'), findsOneWidget);
    final after = yourCards();
    for (final (i, rect) in before.indexed) {
      expect(after[i].center, offsetMoreOrLessEquals(rect.center, epsilon: 0.5));
      expect(after[i].width, moreOrLessEquals(rect.width, epsilon: 0.5));
    }
    await settle();
    await settle();
    expect(tester.takeException(), isNull, reason: 'fits a phone');
    expect(find.text('${recap.serverDrawings}'), findsOneWidget, reason: 'counted up');
    final zoomedOut = yourCards();
    expect(zoomedOut.first.width, lessThan(before.first.width * 0.6), reason: 'zoomed out');
    final middle = zoomedOut.reduce((a, b) => a.expandToInclude(b)).center;
    expect(middle.dx, moreOrLessEquals(180, epsilon: 25), reason: 'yours in the middle');

    await next();
    expect(find.text('+${you.boostStars} ★'), findsOneWidget);
    // The left of the screen goes back.
    await tester.tapAt(const Offset(40, 400));
    await tester.pump();
    await settle();
    expect(find.text('While the entire server drew'), findsOneWidget);
    await next();
    await next();
    expect(find.text('Your biggest fan'), findsOneWidget);
    expect(find.text(you.fan!.player.name), findsOneWidget);
    await next();
    expect(find.text('The player you boosted most'), findsOneWidget);
    expect(find.text(you.favourite!.player.name), findsOneWidget);
    expect(find.text('got ${you.favourite!.value}\u00a0★ from you'), findsOneWidget);
    await next();
    expect(find.text('Your most boosted'), findsOneWidget);
    for (final b in you.top) {
      expect(find.text('${(b.share * 100).round()}%'), findsWidgets);
    }
    await next();
    expect(find.text('The strongest challenger you defeated'), findsOneWidget);
    expect(find.text('${you.bestWin!.yourStars} ★'), findsOneWidget);
    expect(find.text('${you.bestWin!.yourStars - 1} + 1 from win rates'), findsOneWidget);
    await next();
    expect(find.text('Your nemesis'), findsOneWidget);
    expect(find.text('You gave up'), findsOneWidget);
    await next();
    expect(find.text(you.hurrier!.player.name), findsOneWidget);
    for (final message in you.hurrier!.messages) {
      expect(find.text(message), findsOneWidget);
    }

    // What the next season brings: its seven themes.
    await next();
    expect(find.text('Season 2'), findsOneWidget);
    expect(find.text('Seven new worlds to draw'), findsOneWidget);
    for (final theme in DailyTheme.seasons[1]) {
      expect(find.text(theme.label), findsOneWidget, reason: theme.label);
    }
    // Thank you, and a thank-you gift for closing it.
    await next();
    expect(find.text('Thank you!'), findsOneWidget);
    expect(find.text('+${Seasons.recapPulls} pulls'), findsOneWidget);

    // Then the overview: all of it, and the season tables.
    await next();
    expect(find.text('Your season'), findsOneWidget);
    expect(find.text('${you.drawings.length}'), findsOneWidget);
    expect(find.text('+${you.boostStars} ★'), findsOneWidget);
    expect(find.text('boost stars given'), findsNothing, reason: 'not meaningful');
    expect(find.text('favourite · ${you.favourite!.value} ★'), findsOneWidget);
    expect(find.text('Your drawings', skipOffstage: false), findsNothing, reason: 'not needed');
    expect(find.text('Season champions', skipOffstage: false), findsOneWidget);
    for (final stat in PlayerStatKind.values) {
      expect(find.text(stat.label, skipOffstage: false), findsOneWidget);
    }
    final page = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text(PlayerStatKind.mostWins.label),
      200,
      scrollable: page,
    );
    await settle();
    await tester.tap(find.text(PlayerStatKind.mostWins.label));
    await settle();
    expect(find.textContaining(' (you)'), findsOneWidget);

    // A drawing opens its details.
    await tester.ensureVisible(find.text('Best win'));
    await settle();
    await tester.tap(find.text('Best win'));
    await settle();
    expect(find.byType(RecapCardScreen), findsOneWidget);
    expect(find.textContaining('Your best win: '), findsOneWidget);
    expect(find.text('Drawn by'), findsOneWidget);
    await tester.pageBack();
    await settle();
    expect(find.text('Gave up vs ${you.nemesis!.stars} ★'), findsOneWidget);
    final win = you.bestWin!;
    await tester.ensureVisible(find.text('Best win'));
    await tester.tap(find.text('Best win'));
    await settle();
    expect(
      find.textContaining(
        'Your best win: ${win.yourStars} ★ (${win.yourStars - 1} + 1 from win rates) '
        'vs ${win.stars} ★, on day ${win.day}',
      ),
      findsOneWidget,
    );
    await tester.pageBack();
    await settle();

    // Replay starts the story again.
    await tester.tap(find.text('Replay'));
    await settle();
    expect(find.text('Wrapped'), findsOneWidget);
    // Skip goes straight to the overview.
    await tester.tap(find.text('Skip'));
    await settle();
    expect(find.text('Your season'), findsOneWidget);
  });

  testWidgets('the recap has its own music, and sound effects in step with its pages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 50);
    await game.markTutorialSeen(Tutorial.seasonRecap.key);
    final you = (await game.seasonRecap(1)).you;
    sound.setEffects(true);
    addTearDown(() => sound.setEffects(false));

    await _openRecap(tester, game, beforeTap: sound.played.clear);
    await tester.pump();
    expect(sound.track, GameSound.recapMusicFile, reason: 'its own music');
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
    }

    await settle();
    await settle();
    expect(sound.played, contains('star_drop.mp3'), reason: 'the intro sparkles');

    // The drawings pop up one by one, then chime.
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sound.played.first, 'fight_swing.mp3', reason: 'the page turns with a whoosh');
    final pops = sound.played.where((file) => file == 'recap_pop.mp3').length;
    expect(pops, greaterThan(10), reason: 'a patter of pops');
    expect(pops, lessThanOrEqualTo(you.drawings.length));
    expect(sound.played.last, 'reward.mp3');

    // Everyone's pop up in waves, then chime.
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sound.played.first, 'fight_swing.mp3');
    final waves = sound.played.where((file) => file == 'recap_pop.mp3').length;
    expect(waves, inInclusiveRange(4, 35), reason: 'a sound a wave, not a card');
    expect(sound.played, contains('reward.mp3'));

    // Leaving a page early leaves its sounds unplayed.
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(300, 400));
    await settle();
    expect(sound.played, isNot(contains('reward.mp3')), reason: 'the boosts page was skipped');

    // The podium: a card flipping over for each place.
    await tester.tapAt(const Offset(300, 400));
    await tester.pump();
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    await settle();
    expect(sound.played, [
      'fight_swing.mp3',
      'summon_flip.mp3',
      'summon_flip.mp3',
      'summon_flip.mp3',
    ]);

    // The overview chimes in.
    sound.played.clear();
    await tester.tap(find.text('Skip'));
    await settle();
    expect(sound.played, ['fight_swing.mp3', 'unlock.mp3']);

    // Leaving brings the game's music back.
    await tester.pageBack();
    await settle();
    expect(sound.track, GameSound.musicFile);
  });

  testWidgets("the server page waits for everyone's drawings before it zooms out", (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> openServerPage(Future<void> loaded) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: SeasonRecapScreen(controller: _RecapGame(12, 60, loaded: loaded), season: 1),
        ),
      );
      await tester.pump();
      for (var page = 0; page < 2; page++) {
        await tester.pump(const Duration(seconds: 3));
        await tester.tapAt(const Offset(300, 400));
        await tester.pump();
      }
    }

    double cardWidth() => tester.getRect(find.byType(CardboardCard).first).width;
    Future<void> pumpFor(int seconds) async {
      for (var i = 0; i < seconds * 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Still loading: a spinner for the count, and the camera stays on yours.
    final loaded = Completer<void>();
    await openServerPage(loaded.future);
    final width = cardWidth();
    await pumpFor(5);
    expect(find.text('While the entire server drew'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(cardWidth(), width);
    // All there: off it goes.
    loaded.complete();
    await pumpFor(5);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('72'), findsOneWidget);
    expect(cardWidth(), lessThan(width));

    // They never come: it doesn't wait forever.
    await openServerPage(Completer<void>().future);
    await pumpFor(9);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await pumpFor(6);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('72'), findsOneWidget);
    expect(cardWidth(), lessThan(width));
  });

  // Hundreds of cards, a few, none of yours, or none at all.
  for (final (yours, others) in [(48, 440), (2, 3), (1, 0), (0, 30), (0, 1), (0, 0)]) {
    testWidgets('the server page with $yours challengers of yours and $others others', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = _RecapGame(yours, others);
      await tester.pumpWidget(MaterialApp(home: SeasonRecapScreen(controller: game, season: 1)));
      await tester.pump();
      for (var page = 0; page < 2; page++) {
        await tester.pump(const Duration(seconds: 1));
        await tester.tapAt(const Offset(300, 400));
        await tester.pump();
      }
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      if (yours + others == 0) {
        expect(find.textContaining('sharpening its pencils'), findsOneWidget);
        return;
      }
      expect(find.text('${yours + others}'), findsOneWidget);
      expect(find.text('While the entire server drew'), yours > 0 ? findsOneWidget : findsNothing);
      expect(find.text('The entire server drew'), yours > 0 ? findsNothing : findsOneWidget);
      expect(find.byType(CardboardCard), findsNWidgets(yours));
    });
  }

  testWidgets("before season 2, the heroes menu's recap says when it opens", (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2)
      ..admin = false;
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season highlights');
    await tester.ensureVisible(tile);
    expect(tester.widget<HubTile>(tile).onTap, isNull);
    expect(tester.widget<HubTile>(tile).unavailable, contains('season 2 starts'));
  });

  testWidgets('the season highlights hold every finished season, newest first', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Season 3, so seasons 1 and 2 are over.
    final game = await launchedGame(launchDate: firstMonday, day: 95)
      ..admin = false;
    expect(game.recapSeasons, [1, 2]);
    await game.seenRecap(1);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final menuTile = find.widgetWithText(HubTile, 'Season highlights');
    await tester.ensureVisible(menuTile);
    expect(tester.widget<HubTile>(menuTile).badge, 1, reason: "season 2's isn't seen yet");
    await tester.tap(menuTile);
    await tester.pumpAndSettle();
    final titles = [
      for (final tile in tester.widgetList<HubTile>(find.byType(HubTile))) tile.title,
    ];
    expect(titles, ['Season 3 recap', 'Season 2 recap', 'Season 1 recap']);
    final now = tester.widget<HubTile>(find.widgetWithText(HubTile, 'Season 3 recap'));
    expect(now.onTap, isNull);
    expect(now.unavailable, contains('season 4 starts'));
    expect(tester.widget<HubTile>(find.widgetWithText(HubTile, 'Season 2 recap')).badge, 1);
    expect(tester.widget<HubTile>(find.widgetWithText(HubTile, 'Season 1 recap')).badge, 0);
  });

  testWidgets("server admins can preview the season going on, with its numbers so far", (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Day 20, in season 1: no recap is open yet.
    final game = await launchedGame(launchDate: firstMonday, day: 20);
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    expect(game.canManageServers, isTrue);
    expect(game.recapSeasons, isEmpty);
    final soFar = await game.seasonRecap(1, preview: true);
    expect(soFar.you.drawings, isNotEmpty, reason: 'the drawings so far');
    expect(soFar.you.drawings.every((card) => card.day <= 20 - 2), isTrue);
    await expectLater(game.seasonRecap(2, preview: true), throwsStateError);
    await expectLater(game.seasonRecap(1), throwsStateError, reason: 'not open to players');

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final menuTile = find.widgetWithText(HubTile, 'Season highlights');
    await tester.ensureVisible(menuTile);
    expect(tester.widget<HubTile>(menuTile).onTap, isNotNull, reason: 'admins get in early');
    await tester.tap(menuTile);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(HubTile, 'Season 1 preview'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(
      find.byWidgetPredicate((w) => w is Banner && w.message == 'PREVIEW'),
      findsOneWidget,
      reason: 'marked as a preview',
    );
    expect(find.text('Wrapped'), findsOneWidget);
    final before = game.tickets;
    await tester.tap(find.byIcon(Icons.close_rounded));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(game.tickets, before, reason: 'a preview earns nothing');
  });

  testWidgets('the hub asks you to watch the recap until you have, then its pulls are yours', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 50);
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    Future<void> openHub() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // The demo never pulled, so the launch bonus shows first.
      if (find.text("Let's go").evaluate().isNotEmpty) {
        await tester.tap(find.text("Let's go"));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    await openHub();
    expect(find.text('Season 1, wrapped'), findsOneWidget);
    expect(find.textContaining('a thank-you gift of ${Seasons.recapPulls} pulls'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Season 1, wrapped'), findsNothing);
    expect(find.widgetWithText(HubTile, 'Season 1 recap'), findsNothing, reason: 'not on the hub');

    // Again the next time the hub opens.
    await openHub();
    expect(find.text('Season 1, wrapped'), findsOneWidget);
    final before = game.tickets;
    await tester.tap(find.text('Watch now'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SeasonRecapScreen), findsOneWidget);
    expect(game.tickets, before, reason: 'not before closing it');
    await tester.tap(find.byIcon(Icons.close_rounded));
    // Once the recap is gone, the hub's pulls chip celebrates them.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(game.tickets, before + Seasons.recapPulls, reason: 'closed: the thank-you pulls');
    expect(game.unseenRecaps, isEmpty);
    expect(find.byType(PullsReceived), findsOneWidget, reason: 'they fly into the chip');
    await tester.pump(const Duration(seconds: 5));

    // Seen: no more asking, and no more pulls.
    await openHub();
    expect(find.text('Season 1, wrapped'), findsNothing);
    await game.seenRecap(1);
    expect(game.tickets, before + Seasons.recapPulls, reason: 'once');
  });
}

/// A game whose season 1 recap has as many challengers as asked for, every
/// seventh of the others' drawings failing to load.
class _RecapGame extends MockGameSession {
  _RecapGame(this.yours, this.others, {this.loaded});

  final int yours;
  final int others;

  /// When the others' drawings are loaded; right away by default.
  final Future<void>? loaded;

  @override
  List<int> get unseenRecaps => const [];

  @override
  Future<SeasonRecap> seasonRecap(int season, {bool preview = false}) async {
    final artist = BotArtist(1);
    return SeasonRecap(
      season: season,
      players: const [],
      you: RecapYou(
        drawings: [
          for (var i = 0; i < yours; i++)
            CharacterCard(
              id: '$i',
              subject: 'Sam',
              title: 'Challenger $i',
              rarity: Rarity.basic,
              prompt: 'Challenger',
              artist: 'You',
              sketch: artist.doodle('challenger'),
              day: i + 1,
            ),
        ],
        boostStars: 0,
        top: const [],
      ),
      others: [
        for (var i = 0; i < others; i++)
          (loaded ?? Future<void>.value()).then(
            (_) => i % 7 == 6 ? null : artist.doodle('challenger'),
          ),
      ],
    );
  }
}

/// Opens season 1's recap from the heroes menu's season highlights.
Future<void> _openRecap(
  WidgetTester tester,
  MockGameSession game, {
  VoidCallback? beforeTap,
}) async {
  await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
  await tester.pump();
  final menuTile = find.widgetWithText(HubTile, 'Season highlights');
  await tester.ensureVisible(menuTile);
  await tester.pump();
  await tester.tap(menuTile);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  beforeTap?.call();
  await tester.tap(find.widgetWithText(HubTile, 'Season 1 recap'));
}
