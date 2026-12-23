import 'package:clock/clock.dart';

/// The Christmas days, December 24 to 27 (UTC): every scenery is decorated
/// and the prompt hints are festive (`is_christmas` in the backend's
/// `rules.py`). The days keep the theme of their weekday.
abstract final class Christmas {
  static const greeting = 'Merry Christmas!';

  static bool get isToday => isOn(clock.now());

  static bool isOn(DateTime time) {
    final utc = time.toUtc();
    return utc.month == DateTime.december && utc.day >= 24 && utc.day <= 27;
  }
}
