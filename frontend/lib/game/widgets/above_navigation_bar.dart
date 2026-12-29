import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the app above Android's navigation bar, which would otherwise cover
/// what's at the bottom of a screen or sheet: since Android 15, apps draw
/// behind it. The strip behind the bar gets the theme's background.
///
/// It sits around the app's navigator, e.g. in `MaterialApp.builder`, so
/// screens, sheets, dialogs and messages needn't care. On the web, the
/// browser already does this.
class AboveNavigationBar extends StatelessWidget {
  const AboveNavigationBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return child;
    final scheme = Theme.of(context).colorScheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Only the navigation bar's: the status bar's comes from the screens.
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: scheme.surface,
        systemNavigationBarIconBrightness: switch (scheme.brightness) {
          Brightness.light => Brightness.dark,
          Brightness.dark => Brightness.light,
        },
        systemNavigationBarContrastEnforced: false,
      ),
      child: ColoredBox(
        color: scheme.surface,
        // With the keyboard open, it covers the bar, and there's no strip.
        child: SafeArea(left: false, top: false, right: false, child: child),
      ),
    );
  }
}
