import 'dart:math';

/// Seasons: a season is [weeks] weeks, and season 1 has the launch week (week
/// 0, usually not a full one) on top, so season 1 is weeks 0 to 6, season 2
/// weeks 7 to 12 and so on. The card album numbers its cards by season
/// (season 0 holds the setup drawings). Checked against `shared/rules.json`, like the server's.
abstract final class Seasons {
  static const weeks = 6;

  /// The season of [week] (week 0 is the launch week).
  static int of(int week) => max(week - 1, 0) ~/ weeks + 1;
}
