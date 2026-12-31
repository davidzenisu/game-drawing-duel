import '../game/game_session.dart';
import '../game/rules/daily_loop.dart';
import '../game/rules/models.dart';
import '../game/rules/seasons.dart';
import '../game/rules/themes.dart';
import 'bot_artist.dart';

/// The canned days of the mockup's demo game: what your friends wrote, drew
/// and fought is sample data from fixed tables, not a simulation. Every day
/// looks the same whenever it's asked for, and only your own actions (see
/// `MockGameSession`) add to it.
///
/// On day D, friends drew four challengers ("slots" 0 to 3): you boost the
/// first three on D + 1 and fight the fourth on D + 2, the same steps as
/// online without its pairing rules.
class DemoDays {
  DemoDays({
    required this.players,
    required this.launchedOn,
    required this.bots,
    this.speed = false,
  });

  /// The roster, you included.
  final List<Player> players;

  /// The calendar day of day 1, which sets the themes and the weeks.
  final DateTime launchedOn;

  final BotArtist bots;

  /// A speed mode session: no seasons, its themes mixed
  /// ([DailyTheme.ofSpeedDay]).
  final bool speed;

  static const titles = [
    'Druid of the Delayed 7:42',
    'Lord of the Top Sauna Bench',
    'Brain-Freeze Champion',
    'Explorer of the Sticky Floor',
    'The Nap Emperor',
    'Towel Warlord of Sunbed Row',
    'Smoke Alarm Summoner',
    'Navigator of the Showroom Maze',
    'Baron of the Brunch Table',
    'Ranger of the Dog Park',
    'Windshield Scraper Knight',
    'Astronaut of the Endless Spin',
  ];

  /// The challengers friends draw each day.
  static const slots = 4;

  List<Player> get friends => [
    for (final p in players)
      if (!p.isYou) p,
  ];

  /// The challengers created so far, so each keeps its drawing.
  final Map<String, CharacterCard> _cards = {};

  /// The calendar day [day] falls on.
  DateTime dateOf(int day) => launchedOn.add(Duration(days: day - 1));

  /// The theme of [day]: the one of its weekday in its season, by the week
  /// it falls in (week 0 is the launch week), or in speed mode the one of
  /// the day's set.
  DailyTheme themeOf(int day) {
    final weekday = dateOf(day).weekday - DateTime.monday;
    if (speed) return DailyTheme.ofSpeedDay(day, weekday);
    final week = (weekStart(day) - weekStart(1)) ~/ DateTime.daysPerWeek;
    return DailyTheme.of(season: Seasons.of(week), weekday: weekday);
  }

  /// The first day of [day]'s week, which starts on Monday.
  int weekStart(int day) =>
      day - (launchedOn.add(Duration(days: day - 1)).weekday - DateTime.monday);

  /// The prompt a friend wrote yesterday for you to draw on [day].
  ChallengerPrompt promptToDraw(int day) {
    final author = friends[day % friends.length];
    return ChallengerPrompt(
      id: 'demo-prompt-${day - 1}',
      author: author,
      subject: _subjectFor(author, day),
      theme: themeOf(day + 2),
      title: titles[day % titles.length],
      day: day - 1,
    );
  }

  /// A friend's challenger drawn on [day] in [slot]. Slot 0 is drawn from
  /// [yourPrompt] when you wrote one the day before.
  CharacterCard challenger(int day, int slot, {ChallengerPrompt? yourPrompt}) =>
      _cards.putIfAbsent('demo-challenger-$day-$slot', () {
        final artist = friends[(day + slot) % friends.length];
        final prompt = slot == 0 ? yourPrompt : null;
        final title = prompt?.title ?? titles[(day * slots + slot) % titles.length];
        return CharacterCard(
          id: 'demo-challenger-$day-$slot',
          subject: prompt?.subject.name ?? _subjectFor(artist, day + slot).name,
          title: title,
          rarity: Rarity.hero,
          prompt: 'Challenger: ${themeOf(day + 2).label}',
          artist: artist.name,
          sketch: bots.doodle('challenger', title: title),
          day: day,
          theme: themeOf(day + 2),
        );
      });

  /// A challenger a friend drew on [day] that never fought: a campaign
  /// stage's dud. The mockup's friends draw too few challengers for a world
  /// to leave any of them out, as one on a server with more players does.
  CharacterCard dud(int day) => _cards.putIfAbsent('demo-dud-$day', () {
    final artist = friends[(day + slots) % friends.length];
    final title = titles[(day * slots + slots) % titles.length];
    return CharacterCard(
      id: 'demo-dud-$day',
      subject: _subjectFor(artist, day + slots).name,
      title: title,
      rarity: Rarity.hero,
      prompt: 'Challenger: ${themeOf(day + 2).label}',
      artist: artist.name,
      sketch: bots.doodle('challenger', title: title),
      day: day,
      theme: themeOf(day + 2),
    );
  });

  /// The boost stars friends gave a challenger: 0 to 4, varying by day and
  /// slot, so some fights are won and some lost. The second one drawn on day
  /// 2, 9, 16… gets 8 and the first one drawn on day 3, 10, 17… 6: every
  /// week and a speed session have a clear winner.
  int friendsBoostStars(CharacterCard challenger) {
    final slot = int.tryParse(challenger.id.split('-').last) ?? 0;
    if (slot == 1 && challenger.day % 7 == 2) return 8;
    if (slot == 0 && challenger.day % 7 == 3) return 6;
    return (challenger.day + slot) % 5;
  }

  /// Hurries friends send you on days you have something to draw: one on
  /// even days, two on days 3, 9, 15…
  List<HurryPlan> hurries(int day) {
    final by = [
      if (day.isEven) friends[(day + 1) % friends.length],
      if (day % 6 == 3) ...[friends[day % friends.length], friends[(day + 2) % friends.length]],
    ];
    final hits = Hurries.hits([for (final (i, _) in by.indexed) (0.3 + 0.4 * i) % 1]);
    // Most come with a short message, one of them without.
    const messages = [
      'No pressure 😇',
      'You can do it 💪',
      null,
      'Hurry crew 👩‍🚀',
      'Draw faster, slowpoke 🐢',
    ];
    return [
      for (final (i, p) in by.indexed)
        HurryPlan(by: p.name, left: hits[i], message: messages[(day + i) % messages.length]),
    ];
  }

  /// This week's win rates on [day], from last week's Arena: none before
  /// the first Arena is over (the third week), then the same sample table,
  /// with you in it.
  WeekWinRates winRates(int day, Player you) {
    final start = weekStart(day);
    final f = friends;
    WinRate rate(Player a, Player b, int matchups, int wins, int voters) =>
        WinRate(player: a, against: b, matchups: matchups, wins: wins, voters: voters);
    return WeekWinRates(
      fromDay: start - 7,
      toDay: start - 1,
      rates: start < weekStart(1) + 14
          ? const []
          : [
              // 13 of 15, 11 needed: extra stars.
              rate(f[0], f[1], 15, 13, 5),
              rate(f[1], f[0], 15, 2, 5),
              // 10 of 12, 9 needed.
              rate(f[2], you, 12, 10, 4),
              rate(you, f[2], 12, 2, 4),
              // 8 of 12, 9 needed: none.
              rate(you, f[3], 12, 8, 4),
              rate(f[3], you, 12, 4, 4),
              // 6 of 6, but from 2 voters: none.
              rate(f[1], f[2], 6, 6, 2),
              rate(f[2], f[1], 6, 0, 2),
              // 4 of 4 from 3 voters: just enough.
              rate(f[3], f[0], 4, 4, 3),
              rate(f[0], f[3], 4, 0, 3),
            ],
    );
  }

  /// Someone other than [author] and you to draw, varying with [n].
  Player _subjectFor(Player author, int n) {
    final candidates = friends.where((p) => p.id != author.id).toList();
    return candidates[n % candidates.length];
  }
}
