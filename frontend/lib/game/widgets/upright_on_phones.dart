import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Keeps the game upright on phones: the screens aren't laid out for a
/// phone held sideways, so then a screen asking to turn it upright covers
/// the game (which stays as it was underneath). A browser tab can't lock
/// the rotation itself; the installed web app is locked to portrait by its
/// manifest. Tablets and computers can use any orientation.
class UprightOnPhones extends StatelessWidget {
  const UprightOnPhones({super.key, required this.child});

  final Widget child;

  /// A screen whose shorter side is less than this is a phone's.
  static const phoneShortestSide = 600.0;

  /// Whether a screen of [size] on [platform] is a phone held sideways.
  static bool sideways(Size size, TargetPlatform platform) =>
      (platform == TargetPlatform.android || platform == TargetPlatform.iOS) &&
      size.width > size.height &&
      size.shortestSide < phoneShortestSide;

  @override
  Widget build(BuildContext context) {
    final turn = sideways(MediaQuery.sizeOf(context), defaultTargetPlatform);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Hidden from taps and screen readers while covered.
        IgnorePointer(
          ignoring: turn,
          child: ExcludeSemantics(excluding: turn, child: child),
        ),
        if (turn) const _TurnUpright(),
      ],
    );
  }
}

class _TurnUpright extends StatelessWidget {
  const _TurnUpright();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.screen_rotation_rounded, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'Turn your phone upright',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Drawing Duel is made for playing upright.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
