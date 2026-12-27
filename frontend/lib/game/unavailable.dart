import 'dart:math';

import 'game_session.dart';
import 'rules/daily_loop.dart';

/// Why a menu item can't be used right now, shown when its greyed out
/// button is tapped; null when there's no reason to give.
abstract final class Unavailable {
  static const _over = 'The speed session is over: see the final ranking.';

  /// The last day of speed mode on which [step] has something to do: its
  /// day in the loop after the last prompt day.
  static int _lastSpeedDay(int step) => SpeedMode.lastPromptDay + step - LoopStep.prompt;

  static String? _notYet(GameSession c, int step, String what) {
    if (c.sessionOver) return _over;
    if (c.day < step) return '$what starts on ${c.dayLabel(step)}.';
    if (c.server.isSpeed && c.day > _lastSpeedDay(step)) {
      return 'No more ${what.toLowerCase()} in this session: speed mode ends it on day ${_lastSpeedDay(step)}.';
    }
    return null;
  }

  static String? prompt(GameSession c) {
    if (c.yourPrompt case final prompt?) return 'Done: you chose ${prompt.subject.name} today.';
    return _notYet(c, LoopStep.prompt, 'Choosing a challenger');
  }

  static String? draw(GameSession c) {
    if (c.challengerDrawn) return "Done: you drew today's challenger.";
    return _notYet(c, LoopStep.draw, 'Drawing') ?? 'Nobody wrote you a prompt to draw today.';
  }

  static String? boost(GameSession c) =>
      _notYet(c, LoopStep.boost, 'Boosting') ??
      (c.boostForfeited
          ? "You didn't draw yesterday's challenger, so you can't boost today."
          : 'No challengers were drawn yesterday to boost.');

  static String? fight(GameSession c) {
    if (c.yourFight != null) return null;
    return _notYet(c, LoopStep.fight, 'Fighting') ??
        (c.fightChallenger == null
            ? 'No challenger to fight today.'
            : switch ((
                c.restDays.values,
                c.collection.any((o) => !c.isResting(o) && c.portraysChallenger(o)),
              )) {
                (final days, false) when days.isNotEmpty =>
                  "No heroes are available for fighting today: they're all resting after their fights. "
                      'The first one is ${c.backOn(days.reduce(min))}.',
                (final days, true) when days.isNotEmpty =>
                  'No heroes are available for fighting today: they rest after their fights or portray '
                      "${c.fightChallenger!.subject}, today's challenger. The first one is ${c.backOn(days.reduce(min))}.",
                (_, true) =>
                  'No heroes are available for fighting today: '
                      "they all portray ${c.fightChallenger!.subject}, today's challenger.",
                _ => 'No heroes are available for fighting today.',
              });
  }

  /// Win rates show everyone's basic drawing, so they wait for the first
  /// week to be over: by then, players have met them in fights and pulls.
  static String? winRates(GameSession c) => c.server.isSpeed
      ? 'Speed mode has no win rates.'
      : 'Win rates open once the first week is over, on ${c.dayLabel(c.nextWeekStart)}.';

  /// A season's recap opens when the next season starts; speed mode has no
  /// seasons.
  static String? seasonRecap(GameSession c) => c.server.isSpeed
      ? 'Speed mode has no seasons.'
      : c.recapSeasons.isNotEmpty || c.canManageServers
      ? null
      : seasonRecapOf(c, c.seasonOf(c.day));

  /// [season]'s recap, once it's over.
  static String? seasonRecapOf(GameSession c, int season) => c.recapSeasons.contains(season)
      ? null
      : "Season $season's recap opens when season ${season + 1} starts, "
            'on ${c.dayLabel(c.seasonStart(season + 1))}.';

  /// Replays are of the days before today, from the first fights on.
  static String? fightReplay(GameSession c) => c.day > LoopStep.fight
      ? null
      : 'The first fights are on ${c.dayLabel(LoopStep.fight)}: '
            'replay them from ${c.dayLabel(LoopStep.fight + 1)} on.';

  /// The Arena holds last week's challengers, so it opens in the second
  /// week, and not after a week that left too few for a matchup.
  static String? arena(GameSession c) {
    if (c.server.isSpeed) return 'Speed mode has no Arena.';
    final opens = c.dayLabel(c.nextWeekStart);
    if (c.weekOf(c.day) == 0) return "The Arena opens on $opens, with this week's challengers.";
    return 'No Arena this week: last week left too few challengers to vote on. The next one opens on $opens, '
        "with this week's challengers.";
  }

  /// A week's challengers reach the Trading Post a week after their
  /// campaign world opens.
  static String? tradingPost(GameSession c) => switch (c.tradingPost) {
    null => 'Speed mode has no Trading Post.',
    final post when !post.open =>
      "The Trading Post opens on ${c.dayLabel(post.opensOn)}, a week after the first campaign world, with its week's cards.",
    _ => null,
  };

  static String? weekRanking(GameSession c) =>
      c.server.isSpeed ? 'Speed mode ranks all of its challengers at the end instead.' : null;

  static String? hurry(GameSession c) {
    if (c.hurrySentTo case final target?) {
      return switch (c.hurryMessage) {
        final message? => 'Done: you hurried ${target.name}: "$message"',
        null => "Done: you sent today's hurry to ${target.name}.",
      };
    }
    if (c.sessionOver) return _over;
    return 'Nobody draws a challenger tomorrow: speed mode\'s last drawings are on day ${_lastSpeedDay(LoopStep.draw)}.';
  }
}
