import 'package:flutter/material.dart';

import '../game_session.dart';
import 'final_confirmation.dart';
import 'game_action.dart';

/// Cancelling the server at any point of the game, e.g. when a player drops
/// out, from the account menu. Asks twice, as it ends the server for
/// everyone: the second time only after a countdown.
abstract final class CancelServer {
  static Future<void> confirm(BuildContext context, GameSession session) async {
    final first = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.cancel_outlined),
        title: Text(session.server.isAdmin ? 'Cancel the server?' : 'Drop out of the server?'),
        content: const Text(
          'This cancels the server for everyone and deletes all drawings and '
          'everything played so far. Everyone goes back to creating or joining a server.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep playing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Cancel server'),
          ),
        ],
      ),
    );
    if (first != true || !context.mounted) return;
    final second = await showDialog<bool>(
      context: context,
      builder: (context) => const FinalConfirmation(
        text: 'The drawings are gone for good, this cannot be undone.',
        confirm: 'Cancel for everyone',
        cancel: 'Keep playing',
      ),
    );
    if (second == true && context.mounted) await runGameAction(context, session.cancelServer);
  }
}
