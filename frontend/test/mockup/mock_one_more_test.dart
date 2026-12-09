import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';

import '../helpers.dart';

void main() {
  test("a win's rewards are held while One more is offered, and paid when you stop", () async {
    final game = await wonFirstFight();
    final fight = game.yourFight!;
    expect(fight.held, isTrue);
    expect(game.rewardsHeld, isTrue);
    expect((game.heldPulls, game.heldStars), (1, fight.challengerStars));
    final offered = game.oneMoreChallenger!;
    expect(offered.id, isNot(fight.challenger.id));
    expect(offered.artist, isNot(game.you.name), reason: 'never your own');

    final (tickets, stars) = (game.tickets, game.stars);
    await game.declineOneMore();
    expect((game.tickets, game.stars), (tickets + 1, stars + fight.challengerStars));
    expect(game.rewardsHeld, isFalse);
    expect(game.oneMoreChallenger, isNull, reason: 'gone for the day');
    await game.declineOneMore();
    expect((game.tickets, game.stars), (tickets + 1, stars + fight.challengerStars), reason: 'once');
  });

  test('a One more fight rests the fighters sent before, and a loss loses it all', () async {
    final game = await wonFirstFight();
    final sent = {for (final f in game.yourFight!.fighters) f.card.id};
    final offered = game.oneMoreChallenger!;
    final available = game.fightersAgainst(offered);
    expect(available.map((o) => o.card.id), isNot(containsAll(sent)), reason: 'resting');
    final (tickets, stars) = (game.tickets, game.stars);

    // The weakest one alone, to lose more likely; the stars decide.
    final weakest = [...available]..sort((a, b) => a.card.rarity.stars.compareTo(b.card.rarity.stars));
    await expectLater(game.fightOneMore([weakest.first]), throwsStateError, reason: 'accept first');
    await game.acceptOneMore();
    await game.declineOneMore();
    expect(game.rewardsHeld, isTrue, reason: 'accepted: it must be fought');
    await game.fightOneMore([weakest.first]);
    final more = game.oneMoreFights.single;
    expect((more.oneMore, more.challenger.id), (1, offered.id));
    if (more.fightersWin) {
      // Still held while another challenger is left, else paid.
      if (game.oneMoreChallenger != null) {
        expect(game.heldPulls, 2);
        await game.declineOneMore();
      }
      expect(game.tickets, tickets + 2);
      expect(game.stars, stars + game.yourFight!.challengerStars + more.challengerStars);
    } else {
      expect(game.yourFight!.forfeited, isTrue);
      expect(game.yourFight!.fightersWin, isFalse, reason: 'lost too');
      expect(game.yourFight!.wonOnStars, isTrue);
      expect((game.tickets, game.stars), (tickets, stars), reason: 'nothing paid');
      expect(game.oneMoreChallenger, isNull);
      expect(game.rewardsHeld, isFalse);
    }
  });

  test('leaving an accepted One more loses the rewards, and chance fights it with a random team', () async {
    final game = await wonFirstFight();
    final offered = game.oneMoreChallenger!;
    final sent = {for (final f in game.yourFight!.fighters) f.card.id};
    final (tickets, stars) = (game.tickets, game.stars);
    await game.acceptOneMore();
    expect(game.oneMoreAccepted, isTrue);
    await game.abandonOneMore();
    expect(game.oneMoreAccepted, isFalse);
    final chance = game.oneMoreFights.single;
    expect((chance.byChance, chance.challenger.id), (true, offered.id));
    expect(chance.fighters.map((f) => f.card.id), isNot(containsAll(sent)));
    expect(FightSetup.differentPlayers(chance.fighters.map((f) => f.card)), isTrue);
    expect((game.tickets, game.stars), (tickets, stars), reason: 'no rewards either way');
    expect(game.yourFight!.forfeited, !chance.fightersWin);
    expect((game.rewardsHeld, game.oneMoreChallenger), (false, null));
  });

  test('at most two One more a day', () async {
    final game = await wonFirstFight();
    for (var n = 1; n <= FightSetup.maxOneMore && game.oneMoreChallenger != null; n++) {
      await game.acceptOneMore();
      final team = strongest(game.fightersAgainst(game.oneMoreChallenger!));
      if (team.isEmpty) return;
      await game.fightOneMore(team);
      if (!game.oneMoreFights.last.fightersWin) return;
    }
    expect(game.oneMoreChallenger, isNull, reason: 'three fights at most');
    expect(game.oneMoreFights.length, lessThanOrEqualTo(FightSetup.maxOneMore));
  });

  test('no One more in speed mode', () async {
    final game = await launchedGame(speed: true);
    for (var day = 1; day < LoopStep.fight; day++) {
      await game.advanceDay();
    }
    await game.submitFighters(strongest(game.availableFighters));
    expect(game.oneMoreChallenger, isNull);
    expect(game.rewardsHeld, isFalse);
  });
}
