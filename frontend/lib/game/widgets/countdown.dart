import 'dart:async';

import 'package:flutter/material.dart';

/// The time left until [endsAt], ticking every second: "m:ss left" unless
/// [format] says otherwise. Calls [onDone] once when it runs out, e.g. to
/// load what comes next.
class Countdown extends StatefulWidget {
  const Countdown({
    super.key,
    required this.endsAt,
    this.label,
    this.onDone,
    this.format = minutesLeft,
    this.urgentWithin = const Duration(seconds: 15),
  });

  final DateTime endsAt;

  /// Shown before the time, e.g. "Day 2".
  final String? label;
  final VoidCallback? onDone;

  /// The time left as shown, e.g. "1:05 left".
  final String Function(Duration left) format;

  /// Shown in red, white on the error colour, once less than this is left.
  final Duration urgentWithin;

  /// "1:05 left".
  static String minutesLeft(Duration left) =>
      '${left.inMinutes}:${_twoDigits(left.inSeconds % 60)} left';

  /// "6 days left" while more than a day is left (whole days, rounded down),
  /// then "Ends in 13:04:59".
  static String daysLeft(Duration left) {
    if (left.inDays >= 1) return left.inDays == 1 ? '1 day left' : '${left.inDays} days left';
    return 'Ends in ${_twoDigits(left.inHours)}:${_twoDigits(left.inMinutes % 60)}:${_twoDigits(left.inSeconds % 60)}';
  }

  static String _twoDigits(int n) => n.toString().padLeft(2, '0');

  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _ticker;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void didUpdateWidget(Countdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.endsAt != widget.endsAt) _done = false;
  }

  void _tick() {
    if (!mounted) return;
    setState(() {});
    if (_done || _left > Duration.zero) return;
    _done = true;
    widget.onDone?.call();
  }

  Duration get _left => widget.endsAt.difference(DateTime.now());

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = _left.isNegative ? Duration.zero : _left;
    final urgent = left < widget.urgentWithin;
    final colors = Theme.of(context).colorScheme;
    return Chip(
      backgroundColor: urgent ? colors.error : null,
      side: urgent ? BorderSide.none : null,
      avatar: Icon(Icons.timer_rounded, size: 18, color: urgent ? colors.onError : null),
      label: Text(
        [?widget.label, widget.format(left)].join(' · '),
        style: TextStyle(
          fontFeatures: const [FontFeature.tabularFigures()],
          color: urgent ? colors.onError : null,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
