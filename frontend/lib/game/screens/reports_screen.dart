import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/models.dart';
import '../rules/moderation.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/sketch_canvas.dart';
import 'fight_history_screen.dart';

/// What players reported, newest first, to remove or keep: on the server
/// you're on, for its admin, or on every server ([everywhere]) with what was
/// decided, for players who manage servers.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.session, this.everywhere = false});

  final GameSession session;
  final bool everywhere;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<ReportedContent>? _reports;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // Once built: errors show in a snack bar of the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    final reports = await runGameQuery(
      context,
      () => widget.session.reports(everywhere: widget.everywhere),
    );
    if (!mounted) return;
    setState(() {
      _failed = reports == null && _reports == null;
      _reports = reports ?? _reports;
    });
  }

  static String _consequence(ReportedContent content) => switch (content.kind) {
    ReportKind.drawing =>
      'A grey card takes the place of the drawing and its title, for everyone. It can\'t be '
          'brought back.',
    ReportKind.player => 'Their name on this server becomes "Player" with a number.',
    _ => "It's gone for everyone, and can't be brought back.",
  };

  Future<void> _decide(ReportedContent content, bool remove) async {
    if (remove) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Remove ${_ReportCard.what(content)}?'),
          content: Text(_consequence(content)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await runGameAction(
      context,
      () => widget.session.decideReport(content, remove: remove, everywhere: widget.everywhere),
    );
    // Also if it failed: another admin may have been faster.
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final reports = _reports;
    return Scaffold(
      appBar: AppBar(title: Text(widget.everywhere ? 'Reports of all servers' : 'Reports')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: switch (reports) {
            null when _failed => FilledButton.tonal(
              onPressed: _load,
              child: const Text('Try again'),
            ),
            null => const CircularProgressIndicator(),
            [] => const Padding(
              padding: EdgeInsets.all(32),
              child: Text('No reports.', textAlign: TextAlign.center),
            ),
            _ => ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final content in reports)
                  _ReportCard(
                    // Anew once decided, so a removed drawing loads its placeholder.
                    key: ValueKey((content.id, content.decision)),
                    content: content,
                    everywhere: widget.everywhere,
                    loadSketch: () =>
                        widget.session.reportedSketch(content, everywhere: widget.everywhere),
                    onDecide: (remove) => _decide(content, remove),
                  ),
              ],
            ),
          },
        ),
      ),
    );
  }
}

/// Something reported: what it is, by whom, why, and the buttons to decide.
class _ReportCard extends StatefulWidget {
  const _ReportCard({
    super.key,
    required this.content,
    required this.everywhere,
    required this.loadSketch,
    required this.onDecide,
  });

  final ReportedContent content;
  final bool everywhere;
  final Future<Sketch> Function() loadSketch;
  final ValueChanged<bool> onDecide;

  static String what(ReportedContent content) => switch (content.kind) {
    ReportKind.player => "${content.author}'s name",
    ReportKind.suggestion => "${content.author}'s idea or bug report",
    final kind => "${content.author}'s ${kind?.label ?? 'content'}",
  };

  @override
  State<_ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<_ReportCard> {
  late final Future<Sketch>? _sketch = widget.content.kind == ReportKind.drawing
      ? widget.loadSketch()
      : null;

  @override
  Widget build(BuildContext context) {
    final content = widget.content;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_ReportCard.what(content), style: textTheme.titleMedium),
            Text(
              [
                if (widget.everywhere) 'Server ${content.serverCode}',
                content.reports == 1 ? '1 report' : '${content.reports} reports',
                fightDate(content.reportedAt),
              ].join(' · '),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_sketch case final sketch?) ...[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: FutureBuilder(
                    future: sketch,
                    builder: (context, loaded) => switch (loaded) {
                      AsyncSnapshot(:final data?) => CardboardCard(child: SketchView(data)),
                      AsyncSnapshot(hasError: true) => const Text(
                        "The drawing didn't load, or it's gone.",
                      ),
                      _ => const Center(child: CircularProgressIndicator()),
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SelectableText(content.text, style: textTheme.bodyLarge),
            for (final reason in content.reasons) ...[
              const SizedBox(height: 8),
              Text('Reported because: "$reason"', style: textTheme.bodyMedium),
            ],
            const SizedBox(height: 12),
            if (content.decision != null)
              Text(content.removed ? 'Removed' : 'Kept', style: textTheme.labelLarge),
            if (!content.removed)
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  if (content.decision == null)
                    TextButton(
                      onPressed: () => widget.onDecide(false),
                      child: const Text('Keep it'),
                    ),
                  FilledButton(
                    onPressed: () => widget.onDecide(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
                    child: const Text('Remove'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
