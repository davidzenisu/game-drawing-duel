import 'package:flutter/material.dart';

import '../game_session.dart';
import 'final_confirmation.dart';
import 'game_action.dart';

/// Deleting your account from the account menu. Asks twice, as it can't be
/// undone: the second time only after a countdown.
abstract final class DeleteAccount {
  static Future<void> confirm(BuildContext context, GameSession session) async {
    final first = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_forever_rounded),
        title: const Text('Delete your account?'),
        content: const SingleChildScrollView(
          child: Text(
            'This deletes your sign-in, your name and everything you wrote on Ideas & bugs.\n\n'
            'Running games go on for the others: you show up as "Deleted player" there, and '
            'your drawings stay in the game. Servers that haven\'t started yet are cancelled '
            'for everyone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep my account'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (first != true || !context.mounted) return;
    final second = await showDialog<bool>(
      context: context,
      builder: (context) => const FinalConfirmation(
        text: 'Your account is gone for good, this cannot be undone.',
        confirm: 'Delete for good',
        cancel: 'Keep my account',
      ),
    );
    if (second == true && context.mounted) await runGameAction(context, session.deleteAccount);
  }
}
