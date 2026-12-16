/// Seasons: a season is [weeks] weeks, counted from the launch week (week
/// 1), so season 1 is weeks 1 to 6, season 2 weeks 7 to 12 and so on. The
/// card album numbers its cards by season (season 0 holds the setup
/// drawings). Checked against `shared/rules.json`, like the server's.
abstract final class Seasons {
  static const weeks = 6;

  /// The season of [week] (week 1 is the launch week).
  static int of(int week) => (week - 1) ~/ weeks + 1;
}
