import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../game_session.dart';

/// Covers the game once the installed app is too old for it
/// ([GameSession.updateNeeded]), and leads to its page on Google Play. There's
/// no way past it: nothing the game asks for would be answered.
///
/// It sits above the app's navigator, e.g. in `MaterialApp.builder`, so it
/// covers whatever screen is open.
class UpdateNeeded extends StatelessWidget {
  const UpdateNeeded({super.key, required this.session, required this.child});

  final GameSession session;
  final Widget child;

  static final storePage = Uri.parse(
    'https://play.google.com/store/apps/details?id=com.luvdav.drawing',
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, child) {
      final covered = session.updateNeeded;
      return Stack(
        fit: StackFit.expand,
        children: [
          // Out of reach of taps, keys and screen readers while covered.
          ExcludeFocus(
            excluding: covered,
            child: IgnorePointer(
              ignoring: covered,
              child: ExcludeSemantics(excluding: covered, child: child),
            ),
          ),
          if (covered) const _UpdateScreen(),
        ],
      );
    },
    child: child,
  );
}

class _UpdateScreen extends StatelessWidget {
  const _UpdateScreen();

  Future<void> _openStore() async {
    try {
      await launchUrl(UpdateNeeded.storePage, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Nothing can open it: the text says where to update.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.system_update_rounded, size: 56, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  'Update the game',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Your version of Drawing Duel is too old to go on. '
                  'Get the latest one on Google Play.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: _openStore, child: const Text('Open Google Play')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
