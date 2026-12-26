import 'dart:ui';

/// Daily prompt themes, shown as hand-drawn style backgrounds: every season
/// has its own seven ([seasons]), one per weekday from Monday to Sunday (UTC),
/// listed season by season. The everyday ideas for each come with the prompt
/// hints and premade titles, see `docs/concept/themes.md`.
enum DailyTheme {
  // Season 1.
  forest(
    label: 'Enchanted Forest',
    skyTop: Color(0xFF9ED8C8),
    skyBottom: Color(0xFFF3E7B4),
    hills: [Color(0xFF6FA35A), Color(0xFF4E8A45), Color(0xFF2F6136)],
    accent: Color(0xFFC0622F),
  ),
  beach(
    label: 'Hot Sandy Beaches',
    skyTop: Color(0xFF6EC6F2),
    skyBottom: Color(0xFFFFF1C9),
    hills: [Color(0xFF7FD6E0), Color(0xFF3BA9C9), Color(0xFFF2D49B)],
    accent: Color(0xFFFF8A3D),
  ),
  volcano(
    label: 'Volcano Lair',
    skyTop: Color(0xFF3B1F2B),
    skyBottom: Color(0xFFE0663A),
    hills: [Color(0xFF6B2E2A), Color(0xFF4A2228), Color(0xFF26141A)],
    accent: Color(0xFFFFB627),
  ),
  snow(
    label: 'Frozen Peaks',
    skyTop: Color(0xFFAFC8F0),
    skyBottom: Color(0xFFF2F6FF),
    hills: [Color(0xFFDCE7F7), Color(0xFFB5C9E8), Color(0xFF8AA4CF)],
    accent: Color(0xFF52C7F2),
  ),
  jungle(
    label: 'Misty Jungle',
    skyTop: Color(0xFFB7D3C0),
    skyBottom: Color(0xFFE8F1E4),
    hills: [Color(0xFF4F9A63), Color(0xFF2E7A4C), Color(0xFF1B5236)],
    accent: Color(0xFFE85AAD),
  ),
  space(
    label: 'Outer Space',
    skyTop: Color(0xFF0B0C2A),
    skyBottom: Color(0xFF3A2A6E),
    hills: [Color(0xFF4B3C8C), Color(0xFF32286A), Color(0xFF1C1640)],
    accent: Color(0xFFB98CFF),
  ),
  castle(
    label: 'Royal Castle',
    skyTop: Color(0xFFF7B7A3),
    skyBottom: Color(0xFFFDE9D0),
    hills: [Color(0xFFB8A27A), Color(0xFF8F7B5A), Color(0xFF5E4F3A)],
    accent: Color(0xFF9A5CF5),
  ),
  // Season 2.
  sunken(
    label: 'Sunken City',
    skyTop: Color(0xFF3E93AE),
    skyBottom: Color(0xFFA9E3E0),
    hills: [Color(0xFF5FB3A8), Color(0xFF3D8B8F), Color(0xFF235E6E)],
    accent: Color(0xFFF2C14E),
  ),
  bazaar(
    label: 'Desert Bazaar',
    skyTop: Color(0xFFF6B26B),
    skyBottom: Color(0xFFFFEBC2),
    hills: [Color(0xFFE8C07D), Color(0xFFD49A55), Color(0xFFA8683A)],
    accent: Color(0xFFC2185B),
  ),
  swamp(
    label: 'Mushroom Swamp',
    skyTop: Color(0xFF8FA98A),
    skyBottom: Color(0xFFDCE3C0),
    hills: [Color(0xFF7D8F4E), Color(0xFF5B6E3A), Color(0xFF3B4A2A)],
    accent: Color(0xFFD8433F),
  ),
  temple(
    label: 'Lost Temple',
    skyTop: Color(0xFFC9D6A3),
    skyBottom: Color(0xFFF4EBCF),
    hills: [Color(0xFFA9A27A), Color(0xFF7F8059), Color(0xFF55583D)],
    accent: Color(0xFFE0A526),
  ),
  frontier(
    label: 'Wild West Town',
    skyTop: Color(0xFFF09A5B),
    skyBottom: Color(0xFFFCDDAE),
    hills: [Color(0xFFD9925B), Color(0xFFB36B3E), Color(0xFF7D4527)],
    accent: Color(0xFFFFD166),
  ),
  sky(
    label: 'Sky Islands',
    skyTop: Color(0xFF7FB8F5),
    skyBottom: Color(0xFFFFFFFF),
    hills: [Color(0xFFF4F8FF), Color(0xFF9ED38A), Color(0xFF6AA85E)],
    accent: Color(0xFFFFC94D),
  ),
  candy(
    label: 'Candy Kingdom',
    skyTop: Color(0xFFF9B4D4),
    skyBottom: Color(0xFFFFF0F6),
    hills: [Color(0xFFFFC7A1), Color(0xFFF58BB6), Color(0xFFB86FD8)],
    accent: Color(0xFF5BD1C9),
  );

  const DailyTheme({
    required this.label,
    required this.skyTop,
    required this.skyBottom,
    required this.hills,
    required this.accent,
  });

  /// Each season's themes, Monday to Sunday: season 1's first. A season
  /// without a set of its own keeps the last one's until it's added.
  static const seasons = [
    [forest, beach, volcano, snow, jungle, space, castle],
    [sunken, bazaar, swamp, temple, frontier, sky, candy],
  ];

  /// The theme of [weekday] (Monday 0) in [season] (from 1).
  static DailyTheme of({required int season, required int weekday}) =>
      seasons[season.clamp(1, seasons.length) - 1][weekday];

  /// The theme of a speed mode session's [day] (from 1), on [weekday]
  /// (Monday 0): speed mode has no seasons, so it mixes all of them, each day
  /// the theme of its weekday in the next set (season 1's on day 1, season
  /// 2's on day 2 and so on).
  static DailyTheme ofSpeedDay(int day, int weekday) =>
      seasons[(day - 1) % seasons.length][weekday];

  /// The weekday this theme is on, Monday 0: its place in its season's set.
  int get weekday => index % DateTime.daysPerWeek;

  final String label;
  final Color skyTop;
  final Color skyBottom;
  final List<Color> hills;
  final Color accent;

  bool get isDark => skyTop.computeLuminance() < 0.2;
}
