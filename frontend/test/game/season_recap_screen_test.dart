import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/screens/season_recap_screen.dart';
import 'package:frontend/game/sound.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/hub_tile.dart';

import '../helpers.dart';

void main() {
  test("season 1's recap opens on season 2's first day, for good", () async {
    final game = await launchedGame(launchDate: firstMonday, day: 49);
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
    expect([
      for (final b in you.top) b.stars,
    ], [...you.top.map((b) => b.stars)]..sort((a, b) => b - a));
    expect(you.bestWin!.yourStars, greaterThan(you.bestWin!.stars));
    expect(you.nemesis!.stars, greaterThan(you.nemesis!.yourStars));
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
    final you = (await game.seasonRecap(1)).you;

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season recap');
    await tester.ensureVisible(tile);
    await tester.pump();
    await tester.tap(tile);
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
    await next();
    expect(find.text('+${you.boostStars} ★'), findsOneWidget);
    // The left of the screen goes back.
    await tester.tapAt(const Offset(40, 400));
    await tester.pump();
    await settle();
    expect(find.text('This season you drew'), findsOneWidget);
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
    await next();
    expect(find.text('Your nemesis'), findsOneWidget);
    await next();
    expect(find.text(you.hurrier!.player.name), findsOneWidget);
    for (final message in you.hurrier!.messages) {
      expect(find.text(message), findsOneWidget);
    }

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

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season recap');
    await tester.ensureVisible(tile);
    await tester.pump();
    sound.played.clear();
    await tester.tap(tile);
    await tester.pump();
    expect(sound.track, GameSound.recapMusicFile, reason: 'its own music');
    Future<void> settle() async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
    }

    await settle();
    await settle();
    expect(sound.played, contains('summon_reveal_legend.mp3'), reason: 'the intro sparkles');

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

    // Leaving a page early leaves its sounds unplayed.
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(300, 400));
    await settle();
    expect(sound.played, isNot(contains('reward.mp3')), reason: 'the boosts page was skipped');

    // The podium: third, second, first, rarer and rarer.
    await tester.tapAt(const Offset(300, 400));
    await tester.pump();
    sound.played.clear();
    await tester.tapAt(const Offset(300, 400));
    await settle();
    expect(sound.played, [
      'fight_swing.mp3',
      'summon_reveal_adventurer.mp3',
      'summon_reveal_hero.mp3',
      'summon_reveal_legend.mp3',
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

  testWidgets("before season 2, the heroes menu's recap says when it opens", (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 2);
    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    final tile = find.widgetWithText(HubTile, 'Season recap');
    await tester.ensureVisible(tile);
    expect(tester.widget<HubTile>(tile).onTap, isNull);
    expect(tester.widget<HubTile>(tile).unavailable, contains('season 2 starts'));
  });
}
