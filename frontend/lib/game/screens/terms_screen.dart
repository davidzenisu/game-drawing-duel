import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/themes.dart';
import '../widgets/delete_account.dart';
import '../widgets/game_action.dart';
import '../widgets/terms.dart';
import '../widgets/themed_background.dart';

/// Asks players who already have an account to accept the terms of use, once
/// and again when they change. Until then, the game doesn't go on.
class TermsScreen extends StatefulWidget {
  const TermsScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends State<TermsScreen> {
  bool _accepted = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = widget.controller;
    return Scaffold(
      body: ThemedBackground(
        theme: DailyTheme.forest,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(Icons.gavel_rounded, size: 48, color: theme.colorScheme.primary),
                      const SizedBox(height: 8),
                      Text(
                        'Terms of use',
                        style: theme.textTheme.headlineSmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Drawing Duel has new terms of use. They say what you can draw and write, '
                        'and what happens with it. Accept them to go on playing.',
                        style: theme.textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      AcceptTerms(
                        accepted: _accepted,
                        onChanged: (accepted) => setState(() => _accepted = accepted),
                      ),
                      const SizedBox(height: 16),
                      BusyButton(
                        onPressed: _accepted
                            ? () => runGameAction(context, controller.acceptTerms)
                            : null,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        child: const Text('Go on playing'),
                      ),
                      const SizedBox(height: 8),
                      BusyButton.text(
                        onPressed: () => runGameAction(context, controller.signOut),
                        child: const Text('Sign out'),
                      ),
                      TextButton(
                        onPressed: () => DeleteAccount.confirm(context, controller),
                        style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                        child: const Text('Delete account'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
