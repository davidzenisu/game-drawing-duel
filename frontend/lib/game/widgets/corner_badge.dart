import 'package:flutter/material.dart';

/// A small bubble on the top right of a card or pack: an icon and a short
/// text, like a resting character's days ([RestBadge]) or a waiting pack's
/// time left.
class CornerBadge extends StatelessWidget {
  const CornerBadge({super.key, required this.icon, required this.text, required this.tooltip});

  final IconData icon;
  final String text;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: colors.inverseSurface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: colors.onInverseSurface),
            const SizedBox(width: 2),
            Text(
              text,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.onInverseSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
