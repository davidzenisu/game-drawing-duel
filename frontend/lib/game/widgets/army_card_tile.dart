import 'package:flutter/material.dart';

/// A card that could join an army for a call to arms: its picture
/// ([child]), what it brings to the call's orders ([tags], ticked), and
/// [notes] such as its theme, with [detail] on a line of its own. Greyed out without [onTap].
class ArmyCardTile extends StatelessWidget {
  const ArmyCardTile({
    super.key,
    required this.child,
    required this.notes,
    this.tags = const [],
    this.detail,
    this.onTap,
  });

  final Widget child;
  final List<String> tags;
  final List<String> notes;
  final String? detail;
  final VoidCallback? onTap;

  static const width = 140.0;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Opacity(
        opacity: onTap == null ? 0.4 : 1,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Column(
            children: [
              child,
              const SizedBox(height: 4),
              for (final tag in tags)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_rounded, size: 14, color: scheme.primary),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        tag,
                        style: styles.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              Text(notes.join(' · '), style: styles.labelSmall, textAlign: TextAlign.center),
              if (detail case final detail?)
                Text(detail, style: styles.labelSmall, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
