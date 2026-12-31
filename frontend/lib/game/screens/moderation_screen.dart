import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/models.dart';
import '../rules/moderation.dart';
import '../widgets/game_action.dart';
import '../widgets/report.dart';
import '../widgets/session_builder.dart';
import 'reports_screen.dart';

/// Reporting and blocking the other players of the server you're on, and
/// reporting the messages they sent you lately. Its admin gets to the
/// reports that wait from here ([ReportsScreen]).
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

  void _report(ReportTarget target, String what) =>
      reportContent(context, _session, target, what: what);

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Report or block')),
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
                  if (moderation.canReview) ...[
                    Card(
                      child: ListTile(
                        leading: Badge(
                          isLabelVisible: moderation.openReports > 0,
                          child: const Icon(Icons.flag_rounded),
                        ),
                        title: const Text('Reports'),
                        subtitle: Text(switch (moderation.openReports) {
                          0 => 'Nothing waits for you. You decide as the server\'s admin.',
                          1 => '1 waits for you to decide',
                          final n => '$n wait for you to decide',
                        }),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(builder: (_) => ReportsScreen(session: _session)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text('Players', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    'To report a drawing, open it and tap the flag. Ideas and comments have one too.',
                    style: textTheme.bodySmall,
                  ),
                  for (final player in server.players)
                    if (!player.isYou)
                      _PlayerTile(
                        player: player,
                        joined: server.joined.contains(player.id),
                        blocked: moderation.blocked.contains(player.id),
                        onReport: () => _report(ReportTarget.player(player), player.name),
                        onBlock: (blocked) => _setBlocked(player, blocked),
                      ),
                  if (moderation.messages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Messages to you', style: textTheme.titleMedium),
                    for (final message in moderation.messages)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(message.text),
                        subtitle: Text('${message.by.name} · day ${message.day}'),
                        trailing: IconButton(
                          onPressed: () => _report(
                            ReportTarget(ReportKind.message, message.id),
                            "${message.by.name}'s message",
                          ),
                          tooltip: 'Report message',
                          icon: const Icon(Icons.flag_outlined),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A player with their buttons to report and to block them.
class _PlayerTile extends StatelessWidget {
  const _PlayerTile({
    required this.player,
    required this.joined,
    required this.blocked,
    required this.onReport,
    required this.onBlock,
  });

  final Player player;
  final bool joined;
  final bool blocked;
  final VoidCallback onReport;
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
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: onReport,
          tooltip: 'Report ${player.name}',
          icon: const Icon(Icons.flag_outlined),
        ),
        if (joined)
          blocked
              ? TextButton(onPressed: () => onBlock(false), child: const Text('Unblock'))
              : TextButton(onPressed: () => onBlock(true), child: const Text('Block')),
      ],
    ),
  );
}
