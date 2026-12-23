/// The Christmas days, December 24 to 27 (UTC): the prompt hints handed out
/// are festive (`is_christmas` in the backend's `rules.py`), and so is the
/// scenery of the hub and of the steps their challengers go through. The
/// days keep the theme of their weekday.
abstract final class Christmas {
  static const greeting = 'Merry Christmas!';

  /// How many days it lasts.
  static const days = 4;

  static bool isOn(DateTime time) {
    final utc = time.toUtc();
    return utc.month == DateTime.december && utc.day >= 24 && utc.day < 24 + days;
  }
}
