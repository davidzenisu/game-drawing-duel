import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/models.dart';
import '../widgets/game_action.dart';
import '../widgets/session_builder.dart';

/// Blocking the other players of the server you're on.
class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key, required this.session});

  final GameSession session;

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  GameSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    // Once built: errors show in a snack bar of the screen.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => runGameQuery(context, _session.refreshModeration),
    );
  }

  Future<void> _setBlocked(Player player, bool blocked) async {
    if (blocked) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.block_rounded),
          title: Text('Block ${player.name}?'),
          content: Text(
            "You won't see ${player.name}'s messages, ideas and comments any more, on any server "
            "you share. ${player.name} isn't told, and the game goes on as before: you still see "
            'their drawings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Block'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await runGameAction(context, () => _session.setBlocked(player, blocked: blocked));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Block players')),
      body: SessionBuilder(
        listenable: _session,
        builder: (context) {
          final server = _session.server;
          final moderation = _session.moderation;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final player in server.players)
                    if (!player.isYou)
                      _PlayerTile(
                        player: player,
                        joined: server.joined.contains(player.id),
                        blocked: moderation.blocked.contains(player.id),
                        onBlock: (blocked) => _setBlocked(player, blocked),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A player with the button to block them.
class _PlayerTile extends StatelessWidget {
  const _PlayerTile({
    required this.player,
    required this.joined,
    required this.blocked,
    required this.onBlock,
  });

  final Player player;
  final bool joined;
  final bool blocked;
  final ValueChanged<bool> onBlock;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(player.name),
    subtitle: blocked
        ? const Text('Blocked')
        : joined
        ? null
        : const Text("Hasn't joined yet"),
    trailing: !joined
        ? null
        : blocked
        ? TextButton(onPressed: () => onBlock(false), child: const Text('Unblock'))
        : TextButton(onPressed: () => onBlock(true), child: const Text('Block')),
  );
}
