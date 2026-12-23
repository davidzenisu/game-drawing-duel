import 'package:flutter/material.dart';

import '../../platform/pick_file.dart';
import '../game_session.dart';
import '../rules/content.dart';
import '../rules/content_csv.dart';
import '../rules/models.dart';
import '../rules/setup_plan.dart';
import '../widgets/game_action.dart';

/// For content editors: the prompt hints per theme, and the ones of the
/// Christmas days ([HintPool]), each a description players choose a person
/// and write a title for, and the premade title that stands in if the player
/// who got it writes none. New ones are used from tomorrow on, retired ones
/// until the end of today.
///
/// And the starter prompts of the setup drawings per prompt type, given out
/// from the next setup on.
///
/// Both can also be added many at once from a CSV file (see [ContentCsv]):
/// a file with any wrong row adds nothing.
class ContentScreen extends StatefulWidget {
  const ContentScreen({super.key, required this.controller, this.pickCsv});

  final GameSession controller;

  /// Picks a CSV file and reads it, null if none was picked: the browser's
  /// file picker unless given, e.g. by tests. No upload where there's none.
  final Future<String?> Function()? pickCsv;

  @override
  State<ContentScreen> createState() => _ContentScreenState();
}

/// What the screen manages: the daily prompt hints or the starter prompts.
enum _Kind { daily, setup }

class _ContentScreenState extends State<ContentScreen> {
  _Kind _kind = _Kind.daily;
  HintPool _pool = HintPool.forest;
  List<ContentEntry>? _entries;
  final _description = TextEditingController();
  final _title = TextEditingController();
  bool _busy = false;

  SetupPrompt _prompt = SetupPrompt.basic;
  List<SetupHintEntry>? _setupEntries;
  final _starter = TextEditingController();

  @override
  void initState() {
    super.initState();
    _description.addListener(() => setState(() {}));
    _title.addListener(() => setState(() {}));
    _starter.addListener(() => setState(() {}));
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _description.dispose();
    _title.dispose();
    _starter.dispose();
    super.dispose();
  }

  Future<String?> Function()? get _pickCsv =>
      widget.pickCsv ?? (canPickFile ? () => pickTextFile(accept: '.csv,text/csv') : null);

  /// The text of a CSV file the editor picks, null if none.
  Future<String?> _readCsv() async {
    try {
      return await _pickCsv!();
    } catch (_) {
      if (mounted) _say("Couldn't read the file. Is it a text file in UTF-8?");
      return null;
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Shows why a CSV file was rejected: nothing of it was added.
  Future<void> _showRejected(List<String> problems) {
    const shown = 50;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nothing was added'),
        content: SingleChildScrollView(
          child: Text(
            [
              'Fix the file and upload it again:',
              '',
              ...problems.take(shown),
              if (problems.length > shown) '… and ${problems.length - shown} more.',
            ].join('\n'),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK')),
        ],
      ),
    );
  }

  /// "Added 3: Volcano Lair 2, Frozen Peaks 1." and what was there already.
  static String _uploaded<K>(
    Iterable<K> added,
    String Function(K) label,
    int skipped,
    String when,
  ) {
    final counts = <String, int>{};
    for (final key in added) {
      counts.update(label(key), (n) => n + 1, ifAbsent: () => 1);
    }
    return [
      if (counts.isEmpty)
        'Nothing new to add.'
      else
        'Added ${added.length}: ${[for (final MapEntry(:key, :value) in counts.entries) '$key $value'].join(', ')}. $when',
      if (skipped > 0) '$skipped already there, skipped.',
    ].join(' ');
  }

  Future<void> _uploadHints() async {
    final csv = await _readCsv();
    if (csv == null || !mounted) return;
    final read = ContentCsv.hints(csv);
    if (read.isRejected) return _showRejected(read.problems);
    setState(() => _busy = true);
    final result = await runGameQuery(
      context,
      () => widget.controller.addContentBatch(read.drafts),
      sends: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) return;
    _say(
      _uploaded(
        [for (final e in result.added) e.pool],
        (t) => t.label,
        result.skipped.length,
        'Used from tomorrow on.',
      ),
    );
    await _load();
  }

  Future<void> _uploadSetup() async {
    final csv = await _readCsv();
    if (csv == null || !mounted) return;
    final read = ContentCsv.setupHints(csv);
    if (read.isRejected) return _showRejected(read.problems);
    setState(() => _busy = true);
    final result = await runGameQuery(
      context,
      () => widget.controller.addSetupHintsBatch(read.drafts),
      sends: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) return;
    _say(
      _uploaded(
        [for (final e in result.added) e.prompt],
        (p) => p.label,
        result.skipped.length,
        'Given out from the next setup on.',
      ),
    );
    await _loadSetup();
  }

  /// The upload button with the file's format: its [header] and the keys
  /// of its first column.
  Widget _upload(
    BuildContext context,
    List<String> header,
    Iterable<String> keys,
    Future<void> Function() upload,
  ) {
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Many at once', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Upload a CSV file (UTF-8, commas, at most ${ContentCsv.maxRows} rows) whose first line is '
              '"${header.join(',')}", with ${header.first} one of: ${keys.join(', ')}. '
              'Put a field with a comma in double quotes. A file with any wrong row adds nothing.',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: BusyButton.outlined(
                onPressed: _busy ? null : upload,
                icon: const Icon(Icons.upload_file_rounded),
                child: const Text('Upload CSV'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool get _canAdd =>
      !_busy &&
      _description.text.trim().isNotEmpty &&
      _title.text.trim().isNotEmpty &&
      _title.text.trim().length <= CharacterCard.maxTitleLength;

  Future<void> _load() async {
    setState(() => _entries = null);
    final pool = _pool;
    final entries = await runGameQuery(context, () => widget.controller.contentEntries(pool));
    if (!mounted || pool != _pool) return;
    setState(() => _entries = entries ?? const []);
  }

  Future<void> _add() async {
    final draft = HintDraft(text: _description.text.trim(), premadeTitle: _title.text.trim());
    setState(() => _busy = true);
    final result = await runGameQuery(
      context,
      () => widget.controller.addContent(_pool, [draft]),
      sends: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) return;
    final message = result.added.isEmpty
        ? '${_pool.label} has this description already.'
        : 'Added. It is used from tomorrow on.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (result.added.isEmpty) return;
    _description.clear();
    _title.clear();
    await _load();
  }

  Future<void> _loadSetup() async {
    setState(() => _setupEntries = null);
    final prompt = _prompt;
    final entries = await runGameQuery(context, () => widget.controller.setupHints(prompt));
    if (!mounted || prompt != _prompt) return;
    setState(() => _setupEntries = entries ?? const []);
  }

  Future<void> _addSetup() async {
    final text = _starter.text.trim();
    setState(() => _busy = true);
    final result = await runGameQuery(
      context,
      () => widget.controller.addSetupHints(_prompt, [text]),
      sends: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result == null) return;
    final message = result.added.isEmpty
        ? 'This type has this starter prompt already.'
        : 'Added. It is given out from the next setup on.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    if (result.added.isEmpty) return;
    _starter.clear();
    await _loadSetup();
  }

  Future<void> _retireSetup(SetupHintEntry entry) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retire this starter prompt?'),
        content: Text('"${entry.text}"\n\nSetups started from now on won\'t get it anymore.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Retire'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (await runGameAction(context, () => widget.controller.retireSetupHint(entry))) {
      await _loadSetup();
    }
  }

  void _switchTo(_Kind kind) {
    if (kind == _kind) return;
    setState(() => _kind = kind);
    kind == _Kind.daily ? _load() : _loadSetup();
  }

  Future<void> _retire(ContentEntry entry) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retire this prompt?'),
        content: Text(
          '"${entry.text}" · ${entry.premadeTitle}\n\nIt is still used for the rest of today.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Retire'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (await runGameAction(context, () => widget.controller.retireContent(entry))) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Game content')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SegmentedButton<_Kind>(
                segments: const [
                  ButtonSegment(
                    value: _Kind.daily,
                    label: Text('Daily prompts'),
                    icon: Icon(Icons.today_rounded),
                  ),
                  ButtonSegment(
                    value: _Kind.setup,
                    label: Text('Setup'),
                    icon: Icon(Icons.draw_rounded),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (selection) => _switchTo(selection.single),
              ),
              const SizedBox(height: 16),
              if (_kind == _Kind.setup)
                ..._setupSection(context)
              else ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final pool in HintPool.values)
                      ChoiceChip(
                        label: Text(pool.label),
                        selected: pool == _pool,
                        onSelected: (_) {
                          if (pool == _pool) return;
                          setState(() => _pool = pool);
                          _load();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_pool == HintPool.christmas) ...[
                  const Text(
                    'Handed out from December 24 to 27 (UTC), before the usual prompts. A server gets each '
                    'one only once, so add new ones for the next Christmas.',
                  ),
                  const SizedBox(height: 16),
                ],
                Text('New prompt for ${_pool.label}', style: textTheme.titleMedium),
                const SizedBox(height: 8),
                TextField(
                  controller: _description,
                  enabled: !_busy,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'e.g. a challenger who burns dinner every night',
                    helperText: 'Players read it as "Who is …?"',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _title,
                  enabled: !_busy,
                  maxLength: CharacterCard.maxTitleLength,
                  decoration: const InputDecoration(
                    labelText: 'Premade title',
                    hintText: 'e.g. Smoke Alarm Summoner',
                    helperText: 'Stands in if the player who gets it writes no title',
                    border: OutlineInputBorder(),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: BusyButton(
                    onPressed: _canAdd ? _add : null,
                    icon: const Icon(Icons.add_rounded),
                    child: const Text('Add'),
                  ),
                ),
                if (_pickCsv != null) ...[
                  const SizedBox(height: 8),
                  _upload(context, ContentCsv.hintsHeader, [
                    for (final p in HintPool.values) p.name,
                  ], _uploadHints),
                ],
                const SizedBox(height: 16),
                if (entries == null)
                  const Center(
                    child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
                  )
                else if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No prompts for ${_pool.label} yet.', textAlign: TextAlign.center),
                  )
                else ...[
                  Text('${entries.length} in use', style: textTheme.titleSmall),
                  for (final entry in entries)
                    ListTile(
                      title: Text(entry.text),
                      subtitle: Text(entry.premadeTitle),
                      trailing: IconButton(
                        tooltip: 'Retire',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _retire(entry),
                      ),
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _setupSection(BuildContext context) {
    final entries = _setupEntries;
    final textTheme = Theme.of(context).textTheme;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final prompt in SetupPrompt.values)
            ChoiceChip(
              label: Text('${prompt.label} ${'★' * prompt.rarity.stars}'),
              selected: prompt == _prompt,
              onSelected: (_) {
                if (prompt == _prompt) return;
                setState(() => _prompt = prompt);
                _loadSetup();
              },
            ),
        ],
      ),
      const SizedBox(height: 16),
      Text('New starter prompt', style: textTheme.titleMedium),
      const SizedBox(height: 8),
      TextField(
        controller: _starter,
        enabled: !_busy,
        decoration: const InputDecoration(
          labelText: 'Starter prompt',
          hintText: 'e.g. Them by night',
          helperText: 'What the drawing shows of the person drawn',
          border: OutlineInputBorder(),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: BusyButton(
          onPressed: !_busy && _starter.text.trim().isNotEmpty ? _addSetup : null,
          icon: const Icon(Icons.add_rounded),
          child: const Text('Add'),
        ),
      ),
      if (_pickCsv != null) ...[
        const SizedBox(height: 8),
        _upload(context, ContentCsv.setupHeader, [
          for (final p in SetupPrompt.values) p.name,
        ], _uploadSetup),
      ],
      const SizedBox(height: 16),
      if (entries == null)
        const Center(
          child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
        )
      else if (entries.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No starter prompts for this type yet: it shows "${_prompt.hint}"',
            textAlign: TextAlign.center,
          ),
        )
      else ...[
        Text('${entries.length} in use', style: textTheme.titleSmall),
        for (final entry in entries)
          ListTile(
            title: Text(entry.text),
            trailing: IconButton(
              tooltip: 'Retire',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () => _retireSetup(entry),
            ),
          ),
      ],
    ];
  }
}
