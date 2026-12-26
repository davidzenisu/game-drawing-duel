import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/screens/daily_hub_screen.dart';
import 'package:frontend/game/screens/heroes_menu_screen.dart';
import 'package:frontend/game/tutorials.dart';
import 'package:frontend/game/unavailable.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../helpers.dart';

Future<MockGameSession> _speed(int day) => launchedGame(
  others: ['Alex', 'Sam', 'Robin', 'Kim'],
  launchDate: firstMonday,
  speed: true,
  day: day,
);

void main() {
  test('a regular server explains the steps that have not started', () async {
    final game = await launchedGame(launchDate: firstMonday);
    expect(Unavailable.draw(game), 'Drawing starts on Tuesday, 6 October.');
    expect(Unavailable.boost(game), 'Boosting starts on Wednesday, 7 October.');
    final day3 = await launchedGame(launchDate: firstMonday, day: 3);
    expect(
      Unavailable.boost(day3),
      "You didn't draw yesterday's challenger, so you can't boost today.",
    );
    expect(Unavailable.fight(game), 'Fighting starts on Thursday, 8 October.');
    expect(Unavailable.weekRanking(game), isNull, reason: "this week's player stats from day 1 on");
    expect(
      Unavailable.winRates(game),
      'Win rates open once the first week is over, on Monday, 12 October.',
    );
    expect(
      Unavailable.fightReplay(game),
      'The first fights are on Thursday, 8 October: replay them from Friday, 9 October on.',
    );

    await game.submitPrompt('Sunburnt', game.promptCandidates.first);
    expect(Unavailable.prompt(game), 'Done: you chose ${game.yourPrompt!.subject.name} today.');
    await game.sendHurry(game.otherPlayers.first);
    expect(
      Unavailable.hurry(game),
      "Done: you sent today's hurry to ${game.otherPlayers.first.name}.",
    );
    final withMessage = await launchedGame();
    await withMessage.sendHurry(withMessage.otherPlayers.first, message: ' Tick tock ⏰ ');
    expect(
      Unavailable.hurry(withMessage),
      'Done: you hurried ${withMessage.otherPlayers.first.name}: "Tick tock ⏰"',
    );
  });

  test('speed mode explains the steps it is done with', () async {
    final day5 = await _speed(5);
    expect(Unavailable.prompt(day5), contains('speed mode ends it on day 3'));
    expect(Unavailable.draw(day5), contains('speed mode ends it on day 4'));
    expect(Unavailable.hurry(day5), contains("speed mode's last drawings are on day 4"));
    expect(Unavailable.winRates(day5), 'Speed mode has no win rates.');
    expect(Unavailable.weekRanking(day5), contains('at the end instead'));

    final day6 = await _speed(6);
    expect(Unavailable.boost(day6), contains('speed mode ends it on day 5'));

    final over = await _speed(7);
    expect(over.sessionOver, isTrue);
    for (final reason in [
      Unavailable.prompt,
      Unavailable.draw,
      Unavailable.boost,
      Unavailable.fight,
    ]) {
      expect(reason(over), contains('The speed session is over'));
    }
  });

  test('without a hero ready to fight, fighting is greyed out', () async {
    // In speed mode you only own your basic one, which rests after its fight.
    final game = await _speed(4);
    await game.submitFighters(game.availableFighters);
    expect(Unavailable.fight(game), isNull, reason: 'fought today');
    await game.advanceDay();
    expect(game.fightChallenger, isNotNull);
    expect(game.availableFighters, isEmpty);
    expect(game.hasOpenSteps, isFalse, reason: 'nothing left to do');
    expect(
      Unavailable.fight(game),
      "No heroes are available for fighting today: they're all resting after their fights. "
      'The first one is back tomorrow.',
    );
  });

  test("with only heroes of the challenger's player, fighting is greyed out", () async {
    // In speed mode you start with only your basic one; today's challenger
    // portrays the same player.
    final game = await launchedGame(
      others: ['Alex', 'Sam', 'Robin', 'Kim'],
      launchDate: firstMonday,
      speed: true,
      day: 4,
      create: () => _PortraysYou(seed: 1, launchDate: firstMonday),
    );
    // A day with nothing resting after a fight by chance.
    while (game.restDays.isNotEmpty || game.fightChallenger == null) {
      expect(game.sessionOver, isFalse);
      await game.advanceDay();
    }
    expect(
      game.collection.map((o) => o.card.subject).toSet(),
      hasLength(1),
      reason: 'only your basic one',
    );
    expect(game.availableFighters, isEmpty);
    expect(
      Unavailable.fight(game),
      "No heroes are available for fighting today: they all portray ${game.fightChallenger!.subject}, today's "
      'challenger.',
    );
    await expectLater(game.submitFighters(game.collection), throwsArgumentError);
  });

  testWidgets('tapping a greyed out button tells why', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday);
    for (final tutorial in Tutorial.values) {
      await game.markTutorialSeen(tutorial.key);
    }
    await game.pull(game.tickets);
    await tester.pumpWidget(MaterialApp(home: DailyHubScreen(controller: game)));
    await tester.pump();
    await tester.tap(find.text('Boost challengers'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Boosting starts on Wednesday, 7 October.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));

    await tester.pumpWidget(MaterialApp(home: HeroesMenuScreen(controller: game)));
    await tester.pump();
    await tester.tap(find.text('Fight replay'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text(
        'The first fights are on Thursday, 8 October: replay them from Friday, 9 October on.',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
  });
}

/// A mockup whose challenger to fight always portrays the player your first
/// character portrays.
class _PortraysYou extends MockGameSession {
  _PortraysYou({super.seed, super.launchDate});

  @override
  CharacterCard? get fightChallenger => switch (super.fightChallenger) {
    final c? when collection.isNotEmpty => CharacterCard(
      id: c.id,
      subject: collection.first.card.subject,
      title: c.title,
      rarity: c.rarity,
      prompt: c.prompt,
      artist: c.artist,
      sketch: c.sketch,
      day: c.day,
      theme: c.theme,
    ),
    final c => c,
  };
}
