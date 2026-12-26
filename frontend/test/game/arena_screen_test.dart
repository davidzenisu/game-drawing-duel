import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/screens/arena_screen.dart';
import 'package:frontend/game/screens/ranking_screen.dart';
import 'package:frontend/game/screens/ranking_detail_screen.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/widgets/sketch_canvas.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Lets the vote's animation and the next matchup come in.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// A mockup game whose Arena is [status], none at all with null.
class _ArenaGame extends MockGameSession {
  _ArenaGame() : super(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));

  ArenaStatus? status;

  @override
  ArenaStatus? get arena => status;

  @override
  Future<ArenaRound> arenaRound() async => ArenaRound(status: status);
}

void main() {
  testWidgets(
    'the card is dragged toward the better one, or thrown with ← / →; "Can\'t decide" is a draw',
    (tester) async {
      _phone(tester);
      final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
      await game.startOnDayEight('Pat');
      await tester.pumpWidget(MaterialApp(home: ArenaScreen(controller: game)));
      await _settle(tester);
      expect(find.text("Week 0's challengers"), findsOneWidget);
      expect(find.text('0 of ${Arena.pack} for ${Arena.packStars} ★'), findsOneWidget);

      Future<void> voted(int votes) async {
        await _settle(tester);
        expect(game.arena!.votesToday, votes);
      }

      // An arrow by each drawing points the way that picks it: → top right,
      // ← bottom left; the hints below say it's the card you drag.
      final card = find.byKey(const ValueKey('arena-card'));
      final right = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('arena-arrow-right')),
      );
      final left = find.descendant(
        of: card,
        matching: find.byKey(const ValueKey('arena-arrow-left')),
      );
      expect(right, findsOneWidget);
      expect(left, findsOneWidget);
      final cardCenter = tester.getCenter(card);
      expect(tester.getCenter(right).dx, greaterThan(cardCenter.dx));
      expect(tester.getCenter(right).dy, lessThan(cardCenter.dy));
      expect(tester.getCenter(left).dx, lessThan(cardCenter.dx));
      expect(tester.getCenter(left).dy, greaterThan(cardCenter.dy));
      expect(find.text('← Drag the card'), findsOneWidget);
      expect(find.text('Drag the card →'), findsOneWidget);
      double opacity(Finder arrow) => tester
          .widget<Opacity>(find.descendant(of: arrow, matching: find.byType(Opacity)).first)
          .opacity;

      // Dragging stamps the side the card leans toward and fades the other
      // side's arrow; a short drag goes back.
      final gesture = await tester.startGesture(tester.getCenter(card));
      await gesture.moveBy(const Offset(-45, 0));
      await gesture.moveBy(const Offset(-45, 0));
      await tester.pump();
      expect(find.text('BETTER'), findsOneWidget);
      expect(
        tester.getCenter(find.text('BETTER')).dy,
        greaterThan(tester.getCenter(card).dy),
        reason: 'dragged left: the one bottom left',
      );
      expect(opacity(right), lessThan(0.5));
      expect(opacity(left), 1);
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(
        tester.getCenter(find.text('BETTER')).dy,
        lessThan(tester.getCenter(card).dy),
        reason: 'dragged right: the one top right',
      );
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.up();
      await voted(0);
      expect(find.text('BETTER'), findsNothing, reason: 'back in the middle');

      // Not far enough, even flicked, it springs back: a short flick, or a
      // drag of a quarter of the card's width.
      await tester.fling(card, const Offset(-45, 0), 1500);
      await voted(0);
      await tester.drag(card, const Offset(100, 0));
      await voted(0);

      // Far enough, it flies off: a vote for the left one.
      await tester.drag(card, const Offset(-200, 0));
      await voted(1);
      await tester.drag(card, const Offset(200, 0));
      await voted(2);
      // Flicked, half as far does.
      await tester.fling(card, const Offset(90, 0), 1500);
      await voted(3);
      // → and ← throw it too.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await voted(4);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await voted(5);
      // A draw.
      await tester.tap(find.text("Can't decide"));
      await voted(6);

      final stars = game.stars;
      while (game.arena!.votesToday < Arena.pack) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await _settle(tester);
      }
      expect(game.stars, stars + Arena.packStars);
      expect(find.textContaining('${Arena.packStars} ★ earned'), findsOneWidget);
      expect(find.text("Can't decide"), findsOneWidget, reason: 'voting goes on');
    },
  );

  testWidgets('the drawings take up the screen, on a phone and on a computer', (tester) async {
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
    await game.startOnDayEight('Pat');
    for (final (size, minWidth) in [
      (const Size(400, 900), 190.0),
      (const Size(1400, 900), 200.0),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: ArenaScreen(key: ValueKey(size), controller: game),
        ),
      );
      await _settle(tester);
      // Both drawings of the matchup, and of the next one below.
      expect(find.byType(SketchView), findsNWidgets(4));
      final width = tester.getSize(find.byType(SketchView).last).width;
      expect(width, greaterThan(minWidth), reason: '$size');
      expect(tester.takeException(), isNull);
    }
    addTearDown(tester.view.reset);
  });

  testWidgets('before the second week, the Arena says when it opens', (tester) async {
    _phone(tester);
    final game = await launchedGame(launchDate: DateTime.utc(2026, 11, 4, 9));
    await tester.pumpWidget(MaterialApp(home: ArenaScreen(controller: game)));
    await _settle(tester);
    expect(find.text('The Arena opens next week'), findsOneWidget);
    expect(find.textContaining('On Monday, 9 November, the Arena opens'), findsOneWidget);
    expect(
      Unavailable.arena(game),
      "The Arena opens on Monday, 9 November, with this week's challengers.",
    );
  });

  testWidgets('after a week with too few challengers, there is no Arena', (tester) async {
    _phone(tester);
    final game = _ArenaGame();
    await game.startOnDayEight('Pat');
    expect(Unavailable.arena(game), startsWith('No Arena this week: last week left too few'));
    await tester.pumpWidget(MaterialApp(home: ArenaScreen(controller: game)));
    await _settle(tester);
    expect(find.text('No Arena this week'), findsOneWidget);
    expect(find.text(Unavailable.arena(game)!), findsOneWidget);
    expect(find.textContaining('earned'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: game, view: RankingView.arena),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(Unavailable.arena(game)!), findsOneWidget);
  });

  testWidgets('without a matchup for you, the Arena says so, not that you earned stars', (
    tester,
  ) async {
    _phone(tester);
    final game = _ArenaGame()
      ..status = const ArenaStatus(
        week: 7,
        endsOn: 14,
        challengers: 2,
        votesToday: 0,
        cap: 0,
        pack: 0,
      );
    await game.startOnDayEight('Pat');
    await tester.pumpWidget(MaterialApp(home: ArenaScreen(controller: game)));
    await _settle(tester);
    expect(find.text('Nothing to vote on'), findsOneWidget);
    expect(find.text('Nothing for you to vote on'), findsOneWidget);
    expect(find.textContaining('earned'), findsNothing);
    expect(find.text("That's all for today"), findsNothing);
  });

  testWidgets("the week ranking's Arena view: this week's Arena, then the latest decided one", (
    tester,
  ) async {
    _phone(tester);
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
    await game.startOnDayEight('Pat');
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: game, view: RankingView.arena),
      ),
    );
    await _settle(tester);
    expect(find.textContaining("Week 0's"), findsOneWidget);
    expect(find.textContaining('ratings stay secret'), findsOneWidget);
    await tester.tap(find.text('Last week'));
    await _settle(tester);
    expect(
      find.text('No Arena decided yet. The first one is decided on ${game.dayLabel(15)}.'),
      findsOneWidget,
    );

    while (game.day < 15) {
      await game.advanceDay();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(
          key: const ValueKey('decided'),
          controller: game,
          view: RankingView.arena,
          period: StatPeriod.lastWeek,
        ),
      ),
    );
    await _settle(tester);
    expect(find.textContaining('Arena winner'), findsWidgets);
    expect(find.textContaining('#1 · Arena winner · ★★★★'), findsOneWidget);

    // Only challengers with enough matchups are ranked and crowned; the
    // others are listed below, unranked.
    final ranking = (await game.arenaRanking())!;
    expect(ranking.winners.every((w) => w.qualified), isTrue);
    final unranked = ranking.challengers.where((c) => !c.qualified).toList();
    // Only how often each would beat an average drawing, what places
    // follow; the rest is in its details.
    final top = ranking.winners.first;
    expect(find.text('Beats an average drawing ${top.beatsAverageText}'), findsOneWidget);
    expect(find.textContaining('Rating'), findsNothing);
    expect(find.textContaining('opponents won ${top.opponentsPercent}%'), findsNothing);
    expect(find.textContaining('how often a drawing would beat an average one'), findsOneWidget);
    final second = ranking.challengers.firstWhere((c) => c.qualified && !c.isWinner);
    final row = find.text(second.beatsAverageText).first;
    await tester.ensureVisible(row);
    await _settle(tester);
    expect(find.text(second.record), findsNothing);

    // Tapping one shows who drew it, when, its theme, who wrote its prompt, its
    // rating, its record and how often its opponents won.
    await tester.tap(row);
    await _settle(tester);
    expect(find.byType(ArenaDetailScreen), findsOneWidget);
    final shown = tester.widget<ArenaDetailScreen>(find.byType(ArenaDetailScreen)).entry;
    final author = shown.promptAuthor!;
    Finder details(Finder finder) =>
        find.descendant(of: find.byType(ArenaDetailScreen), matching: finder);
    expect(details(find.text(shown.card.artist)), findsWidgets);
    expect(details(find.text('Day ${shown.card.day}')), findsOneWidget);
    expect(details(find.text('Theme')), findsOneWidget);
    expect(
      details(find.text(shown.card.scenery.label)),
      findsOneWidget,
      reason: 'the theme of its prompt',
    );
    expect(
      details(find.text(shown.defaultPrompt ? '${author.name} (default)' : author.name)),
      findsOneWidget,
    );
    expect(details(find.text(shown.beatsAverageText)), findsOneWidget);
    await tester.scrollUntilVisible(
      details(find.text('won ${shown.opponentsPercent}%')),
      200,
      scrollable: details(find.byType(Scrollable)).first,
    );
    expect(details(find.text(shown.ratingText)), findsOneWidget);
    expect(details(find.text('Won ${shown.record}')), findsOneWidget);
    await tester.pageBack();
    await _settle(tester);
    await _settle(tester);
    expect(find.byType(ArenaDetailScreen), findsNothing);

    expect(unranked.first.opponentsPercent, isNotNull, reason: 'known, just not shown');
    expect(unranked, isNotEmpty, reason: 'the demo has a few without enough matchups');
    expect(
      ranking.challengers.skipWhile((c) => c.qualified).every((c) => !c.qualified),
      isTrue,
      reason: 'last',
    );
    await tester.scrollUntilVisible(find.text('Not enough matchups'), 200);
    expect(find.text('${unranked.first.matchups} of ${Arena.minMatchups} matchups'), findsWidgets);
  });

  testWidgets("the week ranking's Arena view shows your own ranking from your votes too", (
    tester,
  ) async {
    _phone(tester);
    final game = MockGameSession(seed: 1, launchDate: DateTime.utc(2026, 11, 4, 9));
    await game.startOnDayEight('Pat');
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(controller: game, view: RankingView.arena),
      ),
    );
    await _settle(tester);
    expect(find.textContaining('Pick My votes'), findsOneWidget);
    await tester.tap(find.text('My votes'));
    await _settle(tester);
    expect(find.textContaining("You haven't voted"), findsOneWidget);
    expect(find.text('Not voted on'), findsOneWidget);

    // Two votes: the one picked first, the one it beat next.
    var round = await game.arenaRound();
    final (first, second) = round.matchup!;
    round = await game.arenaVote(first, second, winner: second);
    await tester.tap(find.byTooltip('Refresh'));
    await _settle(tester);
    expect(find.textContaining('Your votes so far'), findsOneWidget);
    expect(find.textContaining("Everyone's ranking stays secret"), findsOneWidget);
    expect(find.text('Picked 1 of 1'), findsOneWidget);
    expect(find.text('Picked 0 of 1'), findsOneWidget);
    // How often each would beat an average drawing by your votes, what
    // your places follow.
    expect(find.text('75.0%'), findsOneWidget, reason: '1.5 against 0.5: 3 / 4');
    expect(find.text('25.0%'), findsOneWidget);
    expect(find.textContaining('your places follow it'), findsOneWidget);
    expect(find.textContaining('Everyone:'), findsNothing, reason: 'secret this week');
    final mine = (await game.arenaRanking(mine: true, thisWeek: true))!;
    expect(mine.challengers.first.card.id, second.id);
    expect(
      mine.challengers.where((c) => c.card.artist == game.you.name),
      isEmpty,
      reason: 'your drawings left out',
    );

    await tester.tap(find.text('Picked 1 of 1'));
    await _settle(tester);
    Finder details(Finder finder) =>
        find.descendant(of: find.byType(ArenaDetailScreen), matching: finder);
    expect(details(find.text('Place 1 by your votes')), findsOneWidget);
    expect(
      details(find.text('Secret until the Arena is decided on ${game.dayLabel(15)}')),
      findsOneWidget,
    );
    final picked = mine.challengers.first;
    expect(
      details(find.text('#1 · beats an average drawing ${picked.beatsAverageText}')),
      findsOneWidget,
    );
    expect(
      details(find.text('Rating ${picked.ratingText} · you picked it 1 of 1 times')),
      findsOneWidget,
    );
    await tester.pageBack();
    await _settle(tester);

    // Once decided, next to everyone's places, and everyone's ranking shows
    // your own place in the details.
    while (game.day < 15) {
      await game.advanceDay();
    }
    await tester.pumpWidget(
      MaterialApp(
        home: RankingScreen(
          key: const ValueKey('decided'),
          controller: game,
          view: RankingView.arena,
          period: StatPeriod.lastWeek,
          arenaOf: ArenaRankingOf.mine,
        ),
      ),
    );
    await _settle(tester);
    expect(find.textContaining('Next to each, its place by everyone'), findsOneWidget);
    final decided = (await game.arenaRanking(mine: true))!;
    final top = decided.challengers.first;
    expect(top.card.id, second.id);
    expect(
      find.text(
        top.everyone!.qualified ? 'Everyone: #${top.everyone!.place}' : 'Everyone: not ranked',
      ),
      findsWidgets,
    );
    expect(find.textContaining('Everyone: #'), findsWidgets);
    await tester.tap(find.text('Picked 1 of 1'));
    await _settle(tester);
    expect(
      details(find.text(top.everyone!.ratingText)),
      findsOneWidget,
      reason: "everyone's details",
    );
    expect(
      details(find.text('#1 · beats an average drawing ${top.beatsAverageText}')),
      findsOneWidget,
    );
    await tester.pageBack();
    await _settle(tester);

    await tester.tap(find.text('Everyone'));
    await _settle(tester);
    final everyone = (await game.arenaRanking())!;
    final pickedByEveryone = everyone.challengers.firstWhere((c) => c.card.id == second.id);
    expect(pickedByEveryone.mine!.place, 1);
    final own = everyone.challengers.where((c) => c.own);
    expect(own.every((c) => c.mine == null), isTrue);
  });
}
