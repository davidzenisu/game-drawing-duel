import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/rules/achievements.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/content.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/gacha.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/seasons.dart';
import 'package:frontend/game/rules/setup_plan.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/rules/upgrades.dart';

/// Checks the rules against `shared/rules.json`, which the backend's tests
/// check its own implementation against too.
void main() {
  final rules = jsonDecode(File('../shared/rules.json').readAsStringSync()) as Map<String, dynamic>;
  List<Player> roster(int count) => [
    for (var i = 0; i < count; i++) Player(id: 'p$i', name: 'Player $i'),
  ];

  /// Every artist's subjects as roster indexes.
  List<List<int>> subjects(
    List<Player> players,
    List<DrawingAssignment> Function(List<Player>, int) assign,
  ) => [
    for (var i = 0; i < players.length; i++)
      [for (final a in assign(players, i)) players.indexOf(a.subject)],
  ];

  test('limits', () {
    expect(SetupPlan.minPlayers, rules['players']['min']);
    expect(SetupPlan.maxPlayers, rules['players']['max']);
    expect(SetupPlan.maxServers, rules['max_servers']);
    expect(CharacterCard.maxTitleLength, rules['max_title_length']);
  });

  test('rarities', () {
    expect([
      for (final r in Rarity.values)
        {'name': r.name, 'stars': r.stars, 'draw_seconds': r.drawTime?.inSeconds},
    ], rules['rarities']);
  });

  test('setup prompts', () {
    expect([
      for (final p in SetupPrompt.values)
        {'name': p.name, 'rarity': p.rarity.name, 'based_on': p.basedOn?.name},
    ], rules['setup_prompts']);
  });

  test('setup plans', () {
    expect({
      for (var n = SetupPlan.minPlayers; n <= SetupPlan.maxPlayers; n++)
        '$n': [for (final p in SetupPlan.promptsFor(n)) p.name],
    }, rules['setup_plans']);
    expect([for (final p in SetupPlan.testPrompts) p.name], rules['test_setup']);
  });

  test('speed mode', () {
    final speed = rules['speed'] as Map<String, dynamic>;
    expect(SpeedMode.setup.inSeconds, speed['setup_seconds']);
    expect([for (final d in SpeedMode.days) d.inSeconds], speed['day_seconds']);
    expect(SpeedMode.lastPromptDay, speed['last_prompt_day']);
    for (var n = SetupPlan.minPlayers; n <= SetupPlan.maxPlayers; n++) {
      expect(
        [for (final p in SetupPlan.speedPromptsFor(n)) p.name],
        (speed['setup'] as Map)['$n'],
        reason: '$n',
      );
      final players = roster(n);
      final drawn = [for (var a = 0; a < n; a++) ...SetupPlan.speedAssignmentsFor(players, a)];
      for (final player in players) {
        final ofThem = drawn.where((d) => d.subject.id == player.id).map((d) => d.prompt).toList();
        expect(ofThem, hasLength(2), reason: '$n players: drawn twice');
        expect(ofThem, contains(SetupPrompt.basic));
      }
    }
  });

  test('assignments', () {
    for (final MapEntry(:key, :value) in (rules['assignments'] as Map<String, dynamic>).entries) {
      expect(
        subjects(roster(int.parse(key)), SetupPlan.assignmentsFor),
        value,
        reason: '$key players',
      );
    }
  });

  test('test sessions draw different, random other players', () {
    final random = Random(1);
    for (var n = SetupPlan.minPlayers; n <= SetupPlan.maxPlayers; n++) {
      final players = roster(n);
      final seen = <String>{};
      for (var artist = 0; artist < n; artist++) {
        for (var i = 0; i < 20; i++) {
          final planned = SetupPlan.testAssignmentsFor(players, artist, random);
          expect([for (final a in planned) a.prompt.name], rules['test_setup']);
          final subjects = {for (final a in planned) a.subject.id};
          expect(subjects, hasLength(planned.length));
          expect(subjects, isNot(contains(players[artist].id)));
          seen.addAll(subjects);
        }
      }
      expect(seen, hasLength(n), reason: 'everyone can be drawn');
    }
  });

  test('upgrades', () {
    final upgrades = rules['upgrades'] as Map<String, dynamic>;
    expect({
      for (final r in Rarity.values) r.name: [for (final e in UpgradeTree.pathFor(r)) e.name],
    }, upgrades['paths']);
    expect([for (final e in ElementKind.values) e.name], upgrades['elements']);
    expect({for (final r in Rarity.values) r.name: UpgradeTree.costsFor(r)}, upgrades['costs']);
    for (final rarity in Rarity.values) {
      final costs = UpgradeTree.costsFor(rarity);
      expect(costs, hasLength(UpgradeTree.pathFor(rarity).length), reason: rarity.name);
      expect(costs, [...costs]..sort(), reason: 'never cheaper later');
    }
  });

  test('fights', () {
    final fights = rules['fights'] as Map<String, dynamic>;
    expect(FightSetup.maxFighters, fights['max_fighters']);
    expect(Stars.challengerBase, fights['challenger_stars']);
    expect(Stars.unwinnable, fights['unwinnable_stars']);
    expect(FightSetup.maxOneMore, fights['max_one_more']);
    expect(
      Stars.unwinnable,
      FightSetup.maxFighters * Rarity.legend.stars,
      reason: 'four legends at most tie it',
    );
    for (final [int boostStars, bool unwinnable]
        in (fights['unwinnable_cases'] as List).cast<List>()) {
      expect(Stars.isUnwinnable(boostStars), unwinnable, reason: '$boostStars boost stars');
    }
    expect(Stars.victoryMax, fights['victory_stars_max']);
    for (final [int fighterTotal, int challengerTotal, int stars]
        in (fights['victory_stars_cases'] as List).cast<List>()) {
      expect(
        Stars.victory(fighterTotal, challengerTotal),
        stars,
        reason: '$fighterTotal ★ against $challengerTotal ★',
      );
    }
    expect({for (final rarity in Rarity.values) rarity.name: rarity.restDays}, fights['rest_days']);
    for (final [List team, int boostStars, bool fightersWin]
        in (fights['cases'] as List).cast<List>()) {
      final stars = Stars.ofTeam([for (final name in team) Rarity.values.byName(name as String)]);
      expect(
        Stars.fightersWin(stars, boostStars),
        fightersWin,
        reason: '$team with $boostStars boost stars',
      );
    }
  });

  test('win rates', () {
    final winRates = rules['win_rates'] as Map<String, dynamic>;
    expect(WinRates.matchupsPerVoter, winRates['matchups_per_voter']);
    expect(WinRates.minVoters, winRates['min_voters']);
    expect(WinRates.confidence, winRates['confidence']);
    expect(WinRates.stars, winRates['extra_stars']);
    for (final (matchups, needed) in (winRates['wins_needed'] as List).indexed) {
      expect(WinRates.winsNeeded(matchups), needed, reason: '$matchups matchups');
    }
    for (final [int wins, int matchups, int voters, int extraStars]
        in (winRates['cases'] as List).cast<List>()) {
      expect(
        WinRates.extraStars(wins, matchups, voters),
        extraStars,
        reason: '$wins of $matchups from $voters',
      );
    }
    expect(
      Stars.fightersWin(4, 1, fighterExtraStars: 1),
      isTrue,
      reason: "the fighters' extra stars count",
    );
    expect(Stars.fightersWin(5, 1, challengerExtraStars: 1), isFalse);
  });

  test('boost', () {
    final boost = rules['boost'] as Map<String, dynamic>;
    expect(Boost.challengers, boost['challengers']);
    expect(Boost.stars, boost['stars']);
    final balance = boost['balance'] as Map<String, dynamic>;
    expect(WeeklyBoost.minFights, balance['min_fights']);
    expect([
      for (final (share, stars) in WeeklyBoost.more) [share, stars],
    ], balance['more']);
    expect([
      for (final (share, stars) in WeeklyBoost.fewer) [share, stars],
    ], balance['fewer']);
    expect(
      (WeeklyBoost.minStars, WeeklyBoost.maxStars),
      (balance['min_stars'], balance['max_stars']),
    );
    for (final [int heroWins, int fights, int step] in (balance['cases'] as List).cast<List>()) {
      expect(WeeklyBoost.step(heroWins, fights), step, reason: '$heroWins of $fights');
    }
    for (final [int previous, int step, int stars] in (balance['weeks'] as List).cast<List>()) {
      expect(WeeklyBoost.stars(previous, step), stars, reason: '$previous with $step');
    }
  });

  test('finale', () {
    final finale = rules['finale'] as Map<String, dynamic>;
    expect([for (final rarity in Finale.rarities) rarity.name], finale['rarities']);
    expect(Finale.maxHeroes, Finale.rarities.length);
    for (final [List ranked, List order] in (finale['cases'] as List).cast<List>()) {
      expect(
        Finale.order([
          for (final [int artist, int boost, int artistBoost, int wins, int fights, int day]
              in ranked.cast<List>())
            (artist, boost, artistBoost, wins, fights, day),
        ]),
        order,
        reason: '$ranked',
      );
    }
  });

  test('arena', () {
    final arena = rules['arena'] as Map<String, dynamic>;
    expect([for (final rarity in Arena.rarities) rarity.name], arena['rarities']);
    expect((Arena.pack, Arena.packStars), (arena['pack'], arena['pack_stars']));
    expect(Arena.minMatchups, arena['min_matchups']);
    for (final [int pairsLeft, int daysLeft, int cap]
        in (arena['cap_cases'] as List).cast<List>()) {
      expect(Arena.cap(pairsLeft, daysLeft), cap, reason: '$pairsLeft pairs, $daysLeft days');
    }
  });

  test('campaign', () {
    final campaign = rules['campaign'] as Map<String, dynamic>;
    expect(
      (Campaign.minFights, Campaign.maxFights),
      (campaign['min_fights'], campaign['max_fights']),
    );
    expect(
      (Campaign.stageStars(0, 7), Campaign.stageStars(6, 7)),
      (campaign['first_stage_stars'], campaign['last_stage_stars']),
    );
    expect(
      (Campaign.maxStars, Campaign.maxChallengers),
      (campaign['max_fight_stars'], campaign['max_challengers']),
    );
    expect(Campaign.maxDrawingsPerPlayer, campaign['max_drawings_per_player']);
    expect(Campaign.stagePulls, campaign['stage_pulls']);
    expect(Campaign.supportStars, campaign['support_stars']);
    expect([
      for (final f in Campaign.favourites) [f.percent, f.stars],
    ], campaign['favourites']);
    for (final [List ratings, List stars] in campaign['favourite_cases'] as List) {
      expect(
        Campaign.arenaStars([for (final r in ratings) (r as num?)?.toDouble()]),
        stars,
        reason: '$ratings',
      );
    }
    // Snake case there, camel case here.
    String snake(String name) =>
        name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');
    expect({
      for (final a in CampaignAbility.values) snake(a.name): a.maxBossStars,
    }, campaign['max_boss_stars']);
    expect([for (final m in CampaignMedal.values) m.stars], campaign['medal_stars']);
  });

  test('seasons', () {
    final seasons = rules['seasons'] as Map<String, dynamic>;
    expect(Seasons.weeks, seasons['weeks']);
    expect(Seasons.recapPulls, seasons['recap_pulls']);
    for (final [int week, int season] in (seasons['cases'] as List).cast<List>()) {
      expect(Seasons.of(week), season, reason: 'week $week');
    }
    for (final [int season, int first, int last] in (seasons['week_cases'] as List).cast<List>()) {
      expect(
        (Seasons.firstWeek(season), Seasons.lastWeek(season)),
        (first, last),
        reason: '$season',
      );
    }
  });

  test('stars', () {
    final stars = rules['stars'] as Map<String, dynamic>;
    expect((StarRewards.prompt, StarRewards.challenger), (stars['prompt'], stars['challenger']));
    expect(StarRewards.pullPrice, stars['pull_price']);
    expect(StarRewards.challengerRetries, stars['challenger_retries']);
    expect(StarRewards.weekStat, stars['week_stat']);
    expect(StarRewards.addictRoundWeeks, stars['addict_round_weeks']);
    expect(
      (StarRewards.leastPicked, StarRewards.leastPickedMax),
      (stars['least_picked'], stars['least_picked_max']),
    );
    for (final [List picks, List expected] in (stars['least_picked_cases'] as List).cast<List>()) {
      expect(StarRewards.leastPickedOf(picks.cast<int>()), expected, reason: '$picks');
    }
  });

  test('achievements', () {
    final achievements = rules['achievements'] as Map<String, dynamic>;
    expect({
      for (final MapEntry(:key, :value) in AchievementRewards.playerStars.entries) '$key': value,
    }, achievements['player_stars']);
    expect({
      for (final MapEntry(:key, :value) in AchievementRewards.rarityStars.entries) key.name: value,
    }, achievements['rarity_stars']);
    expect(AchievementRewards.wins, achievements['wins']);
    expect(AchievementRewards.streaks, achievements['streaks']);
    expect(AchievementRewards.closeCalls, achievements['close_calls']);
    expect(AchievementRewards.slayer, achievements['slayer']);
    expect(AchievementRewards.fightStars, achievements['fight_stars']);
    expect(AchievementRewards.speedMaxGoal, achievements['speed_max_goal']);
  });

  test('hurry', () {
    final hurry = rules['hurry'] as Map<String, dynamic>;
    double seconds(Duration d) => d.inMicroseconds / Duration.microsecondsPerSecond;
    expect(seconds(Hurries.cut), hurry['cut_seconds']);
    expect(Hurries.messageMaxLength, hurry['message_max_length']);
    expect(challengerDrawTime.inSeconds, rules['challenger_draw_seconds']);
    expect(
      (seconds(Hurries.firstLeft), seconds(Hurries.lastLeft)),
      (hurry['first_left_seconds'], hurry['last_left_seconds']),
    );
    for (final [List jitters, List hits] in hurry['cases'] as List) {
      final got = Hurries.hits([for (final j in jitters) (j as num).toDouble()]);
      expect(got.length, hits.length);
      for (final (i, hit) in got.indexed) {
        expect(seconds(hit), closeTo(hits[i] as num, 1e-5), reason: '$jitters');
      }
    }
  });

  test('themes', () {
    final themes = rules['themes'] as Map<String, dynamic>;
    expect([
      for (final season in DailyTheme.seasons) [for (final t in season) t.name],
    ], themes['seasons']);
    expect(DailyTheme.values, [for (final season in DailyTheme.seasons) ...season]);
    for (final t in DailyTheme.values) {
      expect(DailyTheme.seasons[t.index ~/ 7][t.weekday], t);
    }
    for (final [season as int, weekday as int, theme] in themes['cases'] as List) {
      expect(
        DailyTheme.of(season: season, weekday: weekday).name,
        theme,
        reason: '$season',
      );
    }
    for (final [day as int, weekday as int, theme] in themes['speed_cases'] as List) {
      expect(DailyTheme.ofSpeedDay(day, weekday).name, theme, reason: '$day');
    }
    expect([for (final p in HintPool.values) ?p.theme], DailyTheme.values);
  });

  group('gacha', () {
    final gacha = rules['gacha'] as Map<String, dynamic>;

    test('numbers', () {
      expect(GachaMachine.launchBonus, gacha['launch_bonus']);
      expect({
        for (final MapEntry(:key, :value) in GachaMachine.rates.entries) key.name: value,
      }, gacha['rates']);
      expect(GachaMachine.beginnerWindow, gacha['beginner_window']);
      expect(GachaMachine.legendPity, gacha['legend_pity']);
      expect(GachaMachine.rateUp, gacha['rate_up']);
    });

    test('tier fallback', () {
      for (final [List available, String wanted, bool guaranteed, String expected]
          in gacha['tier_fallback'] as List) {
        final tier = GachaMachine.closestAvailableTier(
          {for (final r in available) Rarity.values.byName(r as String)},
          Rarity.values.byName(wanted),
          preferHigher: guaranteed,
        );
        expect(tier.name, expected, reason: '$available, $wanted, $guaranteed');
      }
    });
  });

  group('armies', () {
    final armies = rules['armies'] as Map<String, dynamic>;
    Map<String, Object?> byStars(Map<int, Object> table) => {
      for (final MapEntry(:key, :value) in table.entries) '$key': value,
    };

    test('numbers', () {
      expect(byStars(Army.sizes), armies['sizes']);
      expect(byStars(Army.targetFactors), armies['target_factors']);
      expect(byStars(Army.orders), armies['orders']);
      expect(byStars(Army.distinct), armies['distinct']);
      expect(Army.wanted, armies['wanted']);
      for (final [int stars, List week, int target] in armies['target_cases'] as List) {
        expect(Army.target(stars, week.cast<int>()), target, reason: '$stars, $week');
      }
    });

    test('an army meets every rule of its call', () {
      for (final [Map call, List cards, List problems] in armies['cases'] as List) {
        final unmet = armyProblems(
          week: call['week'] as int?,
          size: call['size'] as int,
          target: call['target'] as int,
          wanted: (call['wanted'] as List).cast<String>(),
          orders: [
            for (final o in call['orders'] as List)
              ArmyOrder(
                kind: ArmyOrderKind.byKey(o['kind'] as String),
                count: o['count'] as int,
                players: (o['seats'] as List).cast<String>(),
              ),
          ],
          cards: [
            for (final c in cards)
              ArmyCard(
                id: c['id'] as String,
                theme: c['theme'] as String,
                role: CardRole.values.byName(c['role'] as String),
                stars: c['stars'] as int,
                subject: c['subject'] as String,
                artist: c['artist'] as String,
                week: c['week'] as int? ?? 0,
              ),
          ],
        );
        expect(unmet, problems, reason: '$call');
      }
    });
  });
}
