import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/moderation.dart';
import '../widgets/game_action.dart';
import '../widgets/report.dart';

/// The feedback board of the server you're on: ideas and bug reports its
/// players posted, most upvoted first. Post your own, open one for its
/// details, and upvote the ones you'd like to see done (not your own).
/// Open, in progress and in review ones show; a toggle shows them all.
/// Server admins set their status; their authors confirm them fixed.
/// Players comment on the open, in progress and in review ones.
///
/// Server admins pick any server to work on its board: on another one than
/// the one they're on, they read it, set statuses, comment and remove; the
/// rest is up to its players.
class SuggestionsScreen extends StatefulWidget {
  const SuggestionsScreen({super.key, required this.session});

  final GameSession session;

  @override
  State<SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends State<SuggestionsScreen> {
  List<Suggestion>? _suggestions;
  bool _loading = true;
  bool _failed = false;

  /// Whether rejected and done ones show too.
  bool _showAll = false;

  /// The servers a server admin can pick, once loaded.
  List<GiftServer> _servers = const [];

  /// The server whose board shows.
  late String _serverCode = widget.session.server.code;

  /// Whether it's another server than the one you're on: you're there as a
  /// server admin, not as a player.
  bool get _elsewhere => _serverCode != widget.session.server.code;

  @override
  void initState() {
    super.initState();
    // Once built: errors show in a snack bar of the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      if (widget.session.canManageServers) _loadServers();
    });
  }

  Future<void> _loadServers() async {
    final servers = await runGameQuery(context, widget.session.boardServers);
    if (servers != null && mounted) setState(() => _servers = servers);
  }

  void _pickServer(String? code) {
    if (code == null || code == _serverCode) return;
    setState(() {
      _serverCode = code;
      _suggestions = null;
    });
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final code = _serverCode;
    final suggestions = await runGameQuery(
      context,
      () => widget.session.suggestions(serverCode: code),
    );
    // Another server was picked meanwhile.
    if (!mounted || code != _serverCode) return;
    setState(() {
      _loading = false;
      _failed = suggestions == null && _suggestions == null;
      _suggestions = suggestions ?? _suggestions;
    });
  }

  /// Shows [updated] in place of the suggestion it updates; the order stays
  /// until the next refresh, so nothing jumps away under your finger.
  void _replace(Suggestion updated) {
    setState(
      () => _suggestions = [
        for (final s in _suggestions ?? const <Suggestion>[]) s.id == updated.id ? updated : s,
      ],
    );
  }

  Future<Suggestion?> _vote(Suggestion suggestion) async {
    final updated = await runGameQuery(
      context,
      () => widget.session.voteOn(suggestion, up: !suggestion.voted),
      sends: true,
    );
    if (updated != null && mounted) _replace(updated);
    return updated;
  }

  Future<Suggestion?> _setStatus(Suggestion suggestion, SuggestionStatus status) async {
    final updated = await runGameQuery(
      context,
      () => widget.session.setSuggestionStatus(suggestion, status),
      sends: true,
    );
    if (updated != null && mounted) _replace(updated);
    return updated;
  }

  Future<Suggestion?> _confirmFixed(Suggestion suggestion) async {
    final updated = await runGameQuery(
      context,
      () => widget.session.confirmFixed(suggestion),
      sends: true,
    );
    if (updated == null || !mounted) return null;
    _replace(updated);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Thank you! A pull is waiting for you on the notification board.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    return updated;
  }

  Future<void> _suggest() async {
    final draft = await showDialog<_Draft>(
      context: context,
      builder: (_) => const _SuggestDialog(),
    );
    if (draft == null || !mounted) return;
    final posted = await runGameQuery(
      context,
      () => widget.session.suggest(
        kind: draft.kind,
        title: draft.title,
        description: draft.description,
      ),
      sends: true,
    );
    if (posted == null || !mounted) return;
    // New ones have no upvotes yet: after the upvoted ones, first of the rest.
    final suggestions = [...?_suggestions];
    final at = suggestions.indexWhere((s) => s.votes == 0);
    suggestions.insert(at < 0 ? suggestions.length : at, posted);
    setState(() => _suggestions = suggestions);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Thanks! "${posted.title}" is on the board.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Removes [suggestion] once confirmed; completes with whether it's gone.
  Future<bool> _remove(Suggestion suggestion) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this suggestion?'),
        content: Text(
          suggestion.yours
              ? '"${suggestion.title}" and its upvotes are removed for everyone.'
              : '"${suggestion.title}" by ${suggestion.author} and its upvotes are removed for everyone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    if (!await runGameAction(context, () => widget.session.removeSuggestion(suggestion)) ||
        !mounted) {
      return false;
    }
    setState(
      () => _suggestions = [
        for (final s in _suggestions ?? const <Suggestion>[])
          if (s.id != suggestion.id) s,
      ],
    );
    return true;
  }

  Future<List<SuggestionComment>?> _loadComments(Suggestion suggestion) =>
      runGameQuery(context, () => widget.session.suggestionComments(suggestion));

  Future<SuggestionComment?> _comment(Suggestion suggestion, String text) =>
      runGameQuery(context, () => widget.session.commentOn(suggestion, text), sends: true);

  /// Removes [comment] once confirmed; completes with whether it's gone.
  Future<bool> _removeComment(Suggestion suggestion, SuggestionComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this comment?'),
        content: Text(
          comment.yours
              ? 'Your comment is removed for everyone.'
              : "${comment.author}'s comment is removed for everyone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    return runGameAction(context, () => widget.session.removeComment(suggestion, comment));
  }

  Future<void> _report(ReportTarget target, String what) =>
      reportContent(context, widget.session, target, what: what);

  Future<void> _open(Suggestion suggestion) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SuggestionDetails(
      suggestion: suggestion,
      canSetStatus: widget.session.canManageServers,
      elsewhere: _elsewhere,
      onVote: _vote,
      onRemove: _remove,
      onSetStatus: _setStatus,
      onConfirmFixed: _confirmFixed,
      onLoadComments: _loadComments,
      onComment: _comment,
      onRemoveComment: _removeComment,
      onChanged: _replace,
      onReport: _report,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final suggestions = _suggestions;
    final shown = [
      for (final s in suggestions ?? const <Suggestion>[])
        if (_showAll || s.status.active) s,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ideas & bugs'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            tooltip: 'Refresh',
            icon: _loading && suggestions != null
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: _elsewhere
          ? null
          : FloatingActionButton.extended(
              onPressed: suggestions == null ? null : _suggest,
              icon: const Icon(Icons.add_comment_rounded),
              label: const Text('Suggest'),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              if (widget.session.canManageServers)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: _ServerField(
                    servers: _servers,
                    current: widget.session.server.code,
                    picked: _serverCode,
                    onPick: _pickServer,
                  ),
                ),
              Expanded(
                child: Center(
                  child: switch (suggestions) {
                    null when _failed => _Message(
                      icon: Icons.cloud_off_rounded,
                      text: "The board didn't load.",
                      action: FilledButton.tonal(onPressed: _load, child: const Text('Try again')),
                    ),
                    null => const CircularProgressIndicator(),
                    [] when _elsewhere => const _Message(
                      icon: Icons.lightbulb_outline_rounded,
                      text: 'No ideas or bug reports on this server yet.',
                    ),
                    [] => const _Message(
                      icon: Icons.lightbulb_outline_rounded,
                      text:
                          'No ideas or bug reports yet. Got an idea for the game, or did something go wrong? '
                          'Post it here: the players of this server see it and upvote what matters most.',
                    ),
                    _ => ListView(
                      // Room for the button at the bottom.
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _elsewhere
                                      ? "You're not playing here: as an admin, you can set statuses, comment and remove."
                                      : "Only this server's players and the game's admins see these. Upvote what you'd like to see done.",
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilterChip(
                                label: const Text('Show all'),
                                tooltip: 'Also show rejected and done ones',
                                selected: _showAll,
                                onSelected: (showAll) => setState(() => _showAll = showAll),
                              ),
                            ],
                          ),
                        ),
                        if (shown.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Nothing open, in progress or in review. "Show all" shows the rejected and done ones.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        for (final suggestion in shown)
                          _SuggestionTile(
                            key: ValueKey(suggestion.id),
                            suggestion: suggestion,
                            onTap: () => _open(suggestion),
                            onVote: _elsewhere ? null : () => _vote(suggestion),
                          ),
                      ],
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The server whose board shows, for server admins to pick another.
class _ServerField extends StatelessWidget {
  const _ServerField({
    required this.servers,
    required this.current,
    required this.picked,
    required this.onPick,
  });

  /// Empty until they're loaded.
  final List<GiftServer> servers;

  /// The server you're on.
  final String current;
  final String picked;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      key: ValueKey(servers.isEmpty),
      initialValue: picked,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Server', border: OutlineInputBorder()),
      items: [
        if (servers.every((s) => s.code != current))
          DropdownMenuItem(value: current, child: Text("$current (you're here)")),
        for (final s in servers)
          DropdownMenuItem(
            value: s.code,
            child: Text(
              '${s.code}${s.code == current ? " (you're here)" : ''}${s.speed ? ' (speed)' : ''} · ${s.players.map((p) => p.name).join(', ')}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onPick,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action case final action?) ...[const SizedBox(height: 12), action],
        ],
      ),
    );
  }
}

/// An idea's light bulb or a bug's beetle, in its own colour.
class _KindIcon extends StatelessWidget {
  const _KindIcon(this.kind);

  final SuggestionKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return switch (kind) {
      SuggestionKind.idea => Icon(Icons.lightbulb_rounded, color: colors.tertiary),
      SuggestionKind.bug => Icon(Icons.bug_report_rounded, color: colors.error),
    };
  }
}

/// A suggestion's status, as a small coloured label.
class _StatusBadge extends StatelessWidget {
  const _StatusBadge(this.status);

  final SuggestionStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = switch (status) {
      SuggestionStatus.open => (colors.surfaceContainerHighest, colors.onSurfaceVariant),
      SuggestionStatus.inProgress => (colors.secondaryContainer, colors.onSecondaryContainer),
      SuggestionStatus.inReview => (colors.tertiaryContainer, colors.onTertiaryContainer),
      SuggestionStatus.rejected => (colors.errorContainer, colors.onErrorContainer),
      SuggestionStatus.done => (colors.primaryContainer, colors.onPrimaryContainer),
    };
    return _Badge(status.label, background: background, foreground: foreground);
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, {required this.background, required this.foreground});

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: foreground, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

/// E.g. "today", "yesterday" or "3 days ago".
String _ago(DateTime at) {
  final now = DateTime.now();
  final days = DateUtils.dateOnly(now).difference(DateUtils.dateOnly(at.toLocal())).inDays;
  return switch (days) {
    <= 0 => 'today',
    1 => 'yesterday',
    _ => '$days days ago',
  };
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    super.key,
    required this.suggestion,
    required this.onTap,
    required this.onVote,
  });

  final Suggestion suggestion;
  final VoidCallback onTap;

  /// Null if you can't upvote: you don't play on its server.
  final VoidCallback? onVote;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: _KindIcon(suggestion.kind),
        title: Text(suggestion.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${suggestion.kind.label} · ${suggestion.yours ? 'by you' : 'by ${suggestion.author}'} · ${_ago(suggestion.createdAt)}',
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _StatusBadge(suggestion.status),
                if (suggestion.comments > 0) ...[
                  const SizedBox(width: 12),
                  Semantics(
                    label:
                        '${suggestion.comments} ${suggestion.comments == 1 ? 'comment' : 'comments'}',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                        const SizedBox(width: 4),
                        Text('${suggestion.comments}'),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
        trailing: _VoteButton(suggestion: suggestion, onVote: onVote),
      ),
    );
  }
}

/// The upvotes, and a tap to give yours or take it back; your own
/// suggestions only show theirs.
class _VoteButton extends StatelessWidget {
  const _VoteButton({required this.suggestion, required this.onVote});

  final Suggestion suggestion;

  /// Null if you can't upvote: you don't play on its server.
  final VoidCallback? onVote;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = suggestion.voted ? colors.primary : colors.onSurfaceVariant;
    return Tooltip(
      message: suggestion.yours || onVote == null
          ? 'Upvotes'
          : suggestion.voted
          ? 'Take back your upvote'
          : 'Upvote',
      child: InkResponse(
        onTap: suggestion.yours ? null : onVote,
        radius: 28,
        child: SizedBox(
          width: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                suggestion.voted ? Icons.thumb_up_alt_rounded : Icons.thumb_up_alt_outlined,
                color: color,
              ),
              Text(
                '${suggestion.votes}',
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A suggestion's details, with its upvote button, its status (to set, for
/// server admins), for its author once in review "It's fixed now", and its
/// comments, to add to while it takes them.
class _SuggestionDetails extends StatefulWidget {
  const _SuggestionDetails({
    required this.suggestion,
    required this.canSetStatus,
    required this.elsewhere,
    required this.onVote,
    required this.onRemove,
    required this.onSetStatus,
    required this.onConfirmFixed,
    required this.onLoadComments,
    required this.onComment,
    required this.onRemoveComment,
    required this.onChanged,
    required this.onReport,
  });

  final Suggestion suggestion;

  /// Whether you're a server admin, who sets its status.
  final bool canSetStatus;

  /// Whether it's on a server you're not on: no upvoting, confirming or
  /// reporting.
  final bool elsewhere;
  final Future<Suggestion?> Function(Suggestion) onVote;
  final Future<Suggestion?> Function(Suggestion, SuggestionStatus) onSetStatus;
  final Future<Suggestion?> Function(Suggestion) onConfirmFixed;

  /// Asks first; completes with whether it was removed.
  final Future<bool> Function(Suggestion) onRemove;

  /// Its comments, or null if they didn't load.
  final Future<List<SuggestionComment>?> Function(Suggestion) onLoadComments;
  final Future<SuggestionComment?> Function(Suggestion, String) onComment;

  /// Asks first; completes with whether it was removed.
  final Future<bool> Function(Suggestion, SuggestionComment) onRemoveComment;

  /// Shows the suggestion, with its new comment count, on the board.
  final void Function(Suggestion) onChanged;

  /// Asks why first.
  final Future<void> Function(ReportTarget target, String what) onReport;

  @override
  State<_SuggestionDetails> createState() => _SuggestionDetailsState();
}

class _SuggestionDetailsState extends State<_SuggestionDetails> {
  late Suggestion _suggestion = widget.suggestion;
  bool _voting = false;

  /// Its comments, oldest first, once loaded.
  List<SuggestionComment>? _comments;
  bool _commentsFailed = false;
  final _draft = TextEditingController();
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _loadComments();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    setState(() => _commentsFailed = false);
    final comments = await widget.onLoadComments(_suggestion);
    if (!mounted) return;
    setState(() {
      _commentsFailed = comments == null;
      _comments = comments ?? _comments;
    });
    if (comments != null) _countComments();
  }

  /// Shows how many comments it has now, here and on the board.
  void _countComments() {
    final count = _comments?.length ?? _suggestion.comments;
    if (count == _suggestion.comments) return;
    setState(() => _suggestion = _suggestion.withComments(count));
    widget.onChanged(_suggestion);
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final posted = await widget.onComment(_suggestion, text);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (posted != null) {
        _draft.clear();
        _comments = [...?_comments, posted];
      }
    });
    _countComments();
  }

  Future<void> _removeComment(SuggestionComment comment) async {
    if (!await widget.onRemoveComment(_suggestion, comment) || !mounted) return;
    setState(
      () => _comments = [
        for (final c in _comments ?? const <SuggestionComment>[])
          if (c.id != comment.id) c,
      ],
    );
    _countComments();
  }

  Future<void> _remove() async {
    if (await widget.onRemove(_suggestion) && mounted) Navigator.of(context).pop();
  }

  Future<void> _vote() => _update(widget.onVote);

  Future<void> _setStatus(SuggestionStatus? status) async {
    if (status == null || status == _suggestion.status) return;
    await _update((s) => widget.onSetStatus(s, status));
  }

  Future<void> _confirmFixed() => _update(widget.onConfirmFixed);

  /// Runs [change], one at a time, and shows the suggestion it updated.
  Future<void> _update(Future<Suggestion?> Function(Suggestion) change) async {
    setState(() => _voting = true);
    final updated = await change(_suggestion);
    if (!mounted) return;
    setState(() {
      _voting = false;
      _suggestion = updated ?? _suggestion;
    });
  }

  Widget _commentsSection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final comments = _comments;
    final s = _suggestion;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          s.comments > 0 ? 'Comments (${s.comments})' : 'Comments',
          style: textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        switch (comments) {
          null when _commentsFailed => Row(
            children: [
              const Expanded(child: Text("The comments didn't load.")),
              TextButton(onPressed: _loadComments, child: const Text('Try again')),
            ],
          ),
          null => const Align(
            alignment: Alignment.centerLeft,
            child: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
          [] => Text(
            s.commentable ? 'No comments yet. Anything to add?' : 'No comments.',
            style: textTheme.bodyMedium,
          ),
          _ => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final comment in comments)
                _CommentTile(
                  key: ValueKey(comment.id),
                  comment: comment,
                  onRemove: comment.removable ? () => _removeComment(comment) : null,
                  onReport: widget.elsewhere || !comment.reportable
                      ? null
                      : () => widget.onReport(
                          ReportTarget(ReportKind.comment, comment.id),
                          "${comment.author}'s comment",
                        ),
                ),
            ],
          ),
        },
        const SizedBox(height: 12),
        if (s.commentable)
          TextField(
            controller: _draft,
            enabled: !_sending,
            minLines: 1,
            maxLines: 5,
            maxLength: SuggestionComment.maxLength,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Add a comment',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: _draft.text.trim().isEmpty || _sending ? null : _send,
                tooltip: 'Send',
                icon: const Icon(Icons.send_rounded),
              ),
            ),
          )
        else
          Text(
            "It's ${s.status.label.toLowerCase()}: it takes no more comments.",
            style: textTheme.bodySmall,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final s = _suggestion;
    final votes = '${s.votes} ${s.votes == 1 ? 'upvote' : 'upvotes'}';
    return SafeArea(
      child: SingleChildScrollView(
        // Above the keyboard, while you write a comment.
        padding: EdgeInsets.fromLTRB(24, 0, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _KindIcon(s.kind),
                const SizedBox(width: 8),
                Text(s.kind.label, style: textTheme.labelLarge),
              ],
            ),
            const SizedBox(height: 8),
            Text(s.title, style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${s.yours ? 'By you' : 'By ${s.author}'} · ${_ago(s.createdAt)}',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (widget.canSetStatus && s.status != SuggestionStatus.done)
              DropdownMenu<SuggestionStatus>(
                key: ValueKey(s.status),
                initialSelection: s.status,
                enabled: !_voting,
                label: const Text('Status'),
                onSelected: _setStatus,
                dropdownMenuEntries: [
                  for (final status in SuggestionStatus.settable)
                    DropdownMenuEntry(value: status, label: status.label),
                ],
              )
            else
              _StatusBadge(s.status),
            const SizedBox(height: 16),
            SelectableText(s.description, style: textTheme.bodyLarge),
            const SizedBox(height: 24),
            if (s.confirmable && !widget.elsewhere) ...[
              Text(
                'It\'s ready for your review. Once it works for you, confirm it: '
                'you get a pull as a thank you. Something still wrong? Tell a server admin.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _voting ? null : _confirmFixed,
                icon: const Icon(Icons.check_circle_rounded),
                label: const Text("It's fixed now"),
              ),
              const SizedBox(height: 16),
            ],
            if (s.yours || widget.elsewhere)
              Text(votes, style: textTheme.titleMedium)
            else
              s.voted
                  ? FilledButton.icon(
                      onPressed: _voting ? null : _vote,
                      icon: const Icon(Icons.thumb_up_alt_rounded),
                      label: Text('Upvoted · $votes'),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: _voting ? null : _vote,
                      icon: const Icon(Icons.thumb_up_alt_outlined),
                      label: Text('Upvote · $votes'),
                    ),
            const SizedBox(height: 24),
            _commentsSection(context),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                if (s.removable)
                  TextButton.icon(
                    onPressed: _remove,
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Remove'),
                  ),
                if (!s.yours && !widget.elsewhere)
                  TextButton.icon(
                    onPressed: () =>
                        widget.onReport(ReportTarget(ReportKind.suggestion, s.id), '"${s.title}"'),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Report'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A comment: who wrote it, tagged if they're a server admin, when, and its
/// text; a button to remove it, if you can.
class _CommentTile extends StatelessWidget {
  const _CommentTile({super.key, required this.comment, this.onRemove, this.onReport});

  final SuggestionComment comment;
  final VoidCallback? onRemove;
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${comment.yours ? 'You' : comment.author} · ${_ago(comment.createdAt)}',
                      style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (comment.byAdmin)
                      _Badge('Admin', background: colors.primary, foreground: colors.onPrimary),
                  ],
                ),
                const SizedBox(height: 2),
                SelectableText(comment.text, style: textTheme.bodyMedium),
              ],
            ),
          ),
          if (onReport != null)
            IconButton(
              onPressed: onReport,
              tooltip: 'Report comment',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.flag_outlined),
            ),
          if (onRemove != null)
            IconButton(
              onPressed: onRemove,
              tooltip: 'Remove comment',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }
}

typedef _Draft = ({SuggestionKind kind, String title, String description});

/// Asks for a new suggestion: idea or bug, a title and a description.
class _SuggestDialog extends StatefulWidget {
  const _SuggestDialog();

  @override
  State<_SuggestDialog> createState() => _SuggestDialogState();
}

class _SuggestDialogState extends State<_SuggestDialog> {
  var _kind = SuggestionKind.idea;
  final _title = TextEditingController();
  final _description = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  bool get _complete => _title.text.trim().isNotEmpty && _description.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final bug = _kind == SuggestionKind.bug;
    return AlertDialog(
      title: const Text('Suggest'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<SuggestionKind>(
              segments: const [
                ButtonSegment(
                  value: SuggestionKind.idea,
                  icon: Icon(Icons.lightbulb_rounded),
                  label: Text('Idea'),
                ),
                ButtonSegment(
                  value: SuggestionKind.bug,
                  icon: Icon(Icons.bug_report_rounded),
                  label: Text('Bug'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (kinds) => setState(() => _kind = kinds.single),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              autofocus: true,
              maxLength: Suggestion.maxTitleLength,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Title',
                hintText: bug ? 'e.g. Undo removes two strokes' : 'e.g. A dark mode for the canvas',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _description,
              minLines: 4,
              maxLines: 8,
              maxLength: Suggestion.maxDescriptionLength,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Description',
                hintText: bug
                    ? 'What happened, and what did you expect? Which screen were you on?'
                    : "What would you like, and why?",
                alignLabelWithHint: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _complete
              ? () => Navigator.of(context).pop((
                  kind: _kind,
                  title: _title.text.trim(),
                  description: _description.text.trim(),
                ))
              : null,
          child: const Text('Post'),
        ),
      ],
    );
  }
}
