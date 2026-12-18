import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/models.dart';

const _card = CharacterCard(
  id: 'c',
  subject: 'Sam',
  title: 'Night Shift',
  rarity: Rarity.hero,
  prompt: 'Challenger',
  artist: 'Kim',
  sketch: Sketch.empty,
);

const _player = Player(id: 'p1', name: 'Kim');

FightSetup _fight(int fighters, {int boostStars = 0}) => FightSetup(
  id: 'f',
  owner: _player,
  challenger: _card,
  fighters: List.filled(fighters, const FighterEntry(card: _card)),
  day: 4,
  boostStars: boostStars,
);

void main() {
  test('stars decide the winner, ties go to the challenger', () {
    // Heroes have 3 stars, like a challenger before boosts.
    expect((_fight(1).fighterStars, _fight(1).challengerStars), (3, 3));
    expect(_fight(1).fightersWin, isFalse);
    expect(_fight(2).fightersWin, isTrue);
    // Boost stars add to the challenger's.
    final boosted = _fight(2, boostStars: 3);
    expect((boosted.fighterStars, boosted.challengerStars), (6, 6));
    expect(boosted.fightersWin, isFalse);
    expect(_fight(3, boostStars: 3).fightersWin, isTrue);
  });

  test('a fight given up goes to the challenger; against 16 stars or more it is unwinnable', () {
    FightSetup givenUp(int boostStars, {bool byChance = false}) => FightSetup(
      id: 'f',
      owner: _player,
      challenger: _card,
      fighters: const [],
      day: 4,
      boostStars: boostStars,
      surrendered: true,
      byChance: byChance,
    );
    final weaker = givenUp(Stars.unwinnable - Stars.challengerBase - 1);
    expect(weaker.fightersWin, isFalse);
    expect(weaker.unwinnable, isFalse, reason: '15 stars');
    expect(weaker.countsForGiantSlayer, isFalse);
    final unwinnable = givenUp(Stars.unwinnable - Stars.challengerBase);
    expect((unwinnable.fighterTotal, unwinnable.challengerTotal), (0, 16));
    expect(unwinnable.fightersWin, isFalse, reason: "still the challenger's win");
    expect(unwinnable.unwinnable, isTrue);
    expect(unwinnable.countsForGiantSlayer, isTrue, reason: 'Giant Slayer counts it as a win');
    // Fights that weren't given up are never unwinnable, however strong.
    expect(_fight(4, boostStars: 20).unwinnable, isFalse);
    final week = PlayerWeekDetails(
      player: _player,
      fromDay: 1,
      toDay: 7,
      fights: [weaker, unwinnable, _fight(2)],
    );
    expect(week.countedFights, [unwinnable, week.fights.last]);
  });

  test('fight scripts always end with the decided outcome', () {
    for (var fighters = 1; fighters <= FightSetup.maxFighters; fighters++) {
      for (final fightersWin in [true, false]) {
        for (var seed = 0; seed < 100; seed++) {
          final beats = FightScript.build(
            fighterCount: fighters,
            fightersWin: fightersWin,
            random: Random(seed),
          );
          expect(beats.length, lessThanOrEqualTo(16), reason: 'fights stay short');
          final last = beats.last;
          final reason = '$fighters fighters, fightersWin $fightersWin, seed $seed';
          if (fightersWin) {
            expect(last.challengerHp, 0, reason: reason);
            expect(last.fighterHp.any((hp) => hp > 0), isTrue, reason: reason);
          } else {
            expect(last.challengerHp, greaterThan(0), reason: reason);
            expect(last.fighterHp.every((hp) => hp == 0), isTrue, reason: reason);
          }
        }
      }
    }
  });
}
