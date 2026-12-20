import 'package:flutter/material.dart';

import '../game_session.dart';
import 'corner_badge.dart';

/// The days a character still rests after a fight, on its card in the
/// fighter picker and the collection: a moon and the number of days.
class RestBadge extends StatelessWidget {
  const RestBadge({super.key, required this.days});

  final int days;

  @override
  Widget build(BuildContext context) => CornerBadge(
    icon: Icons.bedtime_rounded,
    text: '${days}d',
    tooltip: 'Resting, ${backIn(days)}',
  );
}
