import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/models.dart';
import '../rules/moderation.dart';
import 'game_action.dart';
import 'session_scope.dart';

/// Asks why, then reports [target] to the admins. [what] names it, e.g.
/// "Sam's comment".
Future<void> reportContent(
  BuildContext context,
  GameSession session,
  ReportTarget target, {
  required String what,
}) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (_) => _ReportDialog(what: what),
  );
  if (reason == null || !context.mounted) return;
  if (!await runGameAction(context, () => session.report(target, reason: reason)) ||
      !context.mounted) {
    return;
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('Thank you for the report. An admin decides what happens with it.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// Asks for the reason of a report, which is optional; pops it, or nothing
/// when cancelled.
class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.what});

  final String what;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.flag_outlined),
    title: Text('Report ${widget.what}?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('An admin looks at it and can remove it. Nobody sees who reported it.'),
          const SizedBox(height: 16),
          TextField(
            controller: _reason,
            minLines: 1,
            maxLines: 4,
            maxLength: 500,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: "What's wrong with it? (optional)",
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_reason.text),
        child: const Text('Report'),
      ),
    ],
  );
}

/// App bar action to report a drawing; not for your own, or outside a
/// server.
class ReportDrawingButton extends StatelessWidget {
  const ReportDrawingButton(this.card, {super.key});

  final CharacterCard card;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    if (session == null || session.phase != GamePhase.daily || card.artist == session.you.name) {
      return const SizedBox.shrink();
    }
    return IconButton(
      onPressed: () => reportContent(
        context,
        session,
        ReportTarget(ReportKind.drawing, card.id),
        what: 'this drawing',
      ),
      tooltip: 'Report drawing',
      icon: const Icon(Icons.flag_outlined),
    );
  }
}
