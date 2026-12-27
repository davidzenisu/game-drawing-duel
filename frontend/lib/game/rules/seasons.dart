import 'dart:math';

/// Seasons: a season is [weeks] weeks, and season 1 has the launch week (week
/// 0, usually not a full one) on top, so season 1 is weeks 0 to 6, season 2
/// weeks 7 to 12 and so on. The card album numbers its cards by season
/// (season 0 holds the setup drawings). Checked against `shared/rules.json`, like the server's.
abstract final class Seasons {
  static const weeks = 6;

  /// The pulls closing a season's recap for the first time earns, once per
  /// season.
  static const recapPulls = 10;

  /// The season of [week] (week 0 is the launch week).
  static int of(int week) => max(week - 1, 0) ~/ weeks + 1;

  /// The first week of [season]: week 0 for season 1, then [weeks] each.
  static int firstWeek(int season) => season == 1 ? 0 : (season - 1) * weeks + 1;

  /// The last week of [season].
  static int lastWeek(int season) => season * weeks;
}
