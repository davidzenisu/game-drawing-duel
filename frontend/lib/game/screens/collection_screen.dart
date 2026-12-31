import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/models.dart';
import '../rules/upgrades.dart';
import '../widgets/session_builder.dart';
import '../widgets/download_drawing_button.dart';
import '../widgets/report.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/rest_badge.dart';
import '../widgets/unlock_celebration.dart';
import 'progress_screen.dart';

class CollectionScreen extends StatefulWidget {
  const CollectionScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

/// What the collection can be narrowed down to, besides the rarity and the
/// player.
enum _Status {
  ready('Upgrade ready'),
  owned('Summoned'),
  missing('Not summoned'),
  resting('Resting');

  const _Status(this.label);

  final String label;
}

/// Which player a character belongs to, for the player filter: the one it
/// shows, or the one who drew it.
enum _PlayerRole {
  subject('Drawing of'),
  artist('Drawn by');

  const _PlayerRole(this.label);

  final String label;
}

/// How the collection is ordered.
enum _Sort {
  cooldown('Cooldown'),
  pool('Pool order'),
  rarity('Rarity'),
  copies('Most copies'),
  name('Name');

  const _Sort(this.label);

  final String label;
}

typedef _Entry = ({CharacterCard card, OwnedCard? owned});

class _CollectionScreenState extends State<CollectionScreen> {
  Rarity? _filter;
  _Status? _status;
  _PlayerRole _role = _PlayerRole.subject;

  /// The player's name to filter by, or null for anyone.
  String? _player;
  _Sort _sort = _Sort.cooldown;

  bool _matches(CharacterCard card, OwnedCard? owned) {
    if (_filter != null && card.rarity != _filter) return false;
    if (_player case final player?) {
      if ((_role == _PlayerRole.subject ? card.subject : card.artist) != player) return false;
    }
    return switch (_status) {
      null => true,
      _Status.ready => owned != null && owned.hasUnspentPoints,
      _Status.owned => owned != null,
      _Status.missing => owned == null,
      _Status.resting => owned != null && widget.controller.isResting(owned),
    };
  }

  int _compare(_Entry a, _Entry b) => switch (_sort) {
    // The ones without a cooldown first, then the ones back soonest.
    _Sort.cooldown => _restDays(a).compareTo(_restDays(b)),
    _Sort.pool => 0,
    _Sort.rarity => b.card.rarity.stars.compareTo(a.card.rarity.stars),
    _Sort.copies => (b.owned?.copies ?? 0).compareTo(a.owned?.copies ?? 0),
    _Sort.name => a.card.subject.toLowerCase().compareTo(b.card.subject.toLowerCase()),
  };

  int _restDays(_Entry entry) => switch (entry.owned) {
    final owned? => widget.controller.restDaysLeft(owned),
    null => 0,
  };

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return SessionBuilder(
      listenable: controller,
      builder: (context) {
        // Every character of the pool, owned or not yet, plus anything you
        // own from outside it (challengers pulled before they left it).
        final collection = controller.collection;
        final pool = controller.pool;
        final owned = {for (final o in collection) o.card.id: o};
        final inPool = {for (final card in pool) card.id};
        final matching = <_Entry>[
          for (final card in pool)
            if (_matches(card, owned[card.id])) (card: card, owned: owned[card.id]),
          for (final o in collection)
            if (!inPool.contains(o.card.id) && _matches(o.card, o)) (card: o.card, owned: o),
        ];
        // Ties keep the pool's order.
        final entries = [
          for (final (_, entry)
              in [...matching.indexed]..sort((a, b) {
                final byKey = _compare(a.$2, b.$2);
                return byKey != 0 ? byKey : a.$1.compareTo(b.$1);
              }))
            entry,
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(
              'Collection ${controller.pool.where((c) => owned.containsKey(c.id)).length}/${controller.pool.length}',
            ),
            actions: [
              IconButton(
                tooltip: 'Progress',
                icon: const Icon(Icons.insights_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => ProgressScreen(controller: controller)),
                ),
              ),
              PopupMenuButton<_Sort>(
                tooltip: 'Sort',
                icon: const Icon(Icons.sort_rounded),
                initialValue: _sort,
                onSelected: (sort) => setState(() => _sort = sort),
                itemBuilder: (context) => [
                  for (final sort in _Sort.values)
                    CheckedPopupMenuItem(
                      value: sort,
                      checked: sort == _sort,
                      child: Text(sort.label),
                    ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('All'),
                      selected: _filter == null,
                      onSelected: (_) => setState(() => _filter = null),
                    ),
                    for (final rarity in Rarity.values)
                      ChoiceChip(
                        label: Text('${'★' * rarity.stars} ${rarity.label}'),
                        selected: _filter == rarity,
                        onSelected: (_) => setState(() => _filter = rarity),
                      ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  spacing: 8,
                  children: [
                    for (final status in _Status.values)
                      FilterChip(
                        label: Text(status.label),
                        selected: _status == status,
                        onSelected: (selected) =>
                            setState(() => _status = selected ? status : null),
                      ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  spacing: 8,
                  children: [
                    DropdownButton<_PlayerRole>(
                      value: _role,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(12),
                      items: [
                        for (final role in _PlayerRole.values)
                          DropdownMenuItem(value: role, child: Text('${role.label}:')),
                      ],
                      onChanged: (role) => setState(() => _role = role!),
                    ),
                    ChoiceChip(
                      label: const Text('Anyone'),
                      selected: _player == null,
                      onSelected: (_) => setState(() => _player = null),
                    ),
                    for (final player in controller.server.players)
                      ChoiceChip(
                        label: Text(player.isYou ? '${player.name} (you)' : player.name),
                        selected: _player == player.name,
                        onSelected: (_) => setState(() => _player = player.name),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: entries.isEmpty
                    ? const Center(child: Text('No characters match these filters.'))
                    : GridView.builder(
                        padding: const EdgeInsets.all(16),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 170,
                          mainAxisExtent: 274,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 20,
                        ),
                        itemCount: entries.length,
                        itemBuilder: (context, index) => switch (entries[index]) {
                          (card: final card, owned: null) => _LockedTile(card: card),
                          (card: _, owned: final OwnedCard owned) => _CollectionTile(
                            owned: owned,
                            restDays: controller.restDaysLeft(owned),
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    CharacterDetailScreen(controller: controller, owned: owned),
                              ),
                            ),
                          ),
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({required this.owned, required this.restDays, required this.onTap});

  final OwnedCard owned;

  /// The days it still rests after a fight, 0 if it's ready.
  final int restDays;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final card = owned.card;
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              // Greyed out while it rests, here only: its details show it
              // as it is.
              Opacity(
                opacity: restDays > 0 ? 0.4 : 1,
                child: Hero(
                  tag: 'standee-${card.id}',
                  child: Standee(
                    card: card,
                    width: 120,
                    effects: owned.shown,
                    element: owned.element,
                  ),
                ),
              ),
              if (restDays > 0) Positioned(top: 0, right: 0, child: RestBadge(days: restDays)),
            ],
          ),
          const SizedBox(height: 6),
          Opacity(
            opacity: restDays > 0 ? 0.4 : 1,
            child: Nameplate(
              name: card.subject,
              title: card.title,
              rarity: card.rarity,
              compact: true,
            ),
          ),
          // Right under its nameplate, with more room before the next row,
          // so it's clear which character it belongs to.
          if (owned.copies > 1 || owned.hasUnspentPoints) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (owned.copies > 1)
                  Text('×${owned.copies}', style: Theme.of(context).textTheme.labelMedium),
                if (owned.copies > 1 && owned.hasUnspentPoints) const SizedBox(width: 6),
                if (owned.hasUnspentPoints)
                  Tooltip(
                    message: 'Upgrade ready',
                    child: CircleAvatar(
                      radius: 9,
                      backgroundColor: colors.error,
                      child: const Icon(Icons.upgrade_rounded, size: 14, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A character of the pool you haven't summoned yet: its name, title and
/// rarity, but not the drawing.
class _LockedTile extends StatelessWidget {
  const _LockedTile({required this.card});

  final CharacterCard card;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Not summoned yet',
      child: Column(
        children: [
          Standee(card: card, width: 120, hidden: true),
          const SizedBox(height: 6),
          Nameplate(name: card.subject, title: card.title, rarity: card.rarity, compact: true),
        ],
      ),
    );
  }
}

/// A character with its upgrade path (skill tree) unlocked by duplicates.
class CharacterDetailScreen extends StatefulWidget {
  const CharacterDetailScreen({super.key, required this.controller, required this.owned});

  final GameSession controller;
  final OwnedCard owned;

  @override
  State<CharacterDetailScreen> createState() => _CharacterDetailScreenState();
}

class _CharacterDetailScreenState extends State<CharacterDetailScreen> {
  ElementKind _element = ElementKind.fire;

  /// Index into the upgrade path being previewed, or null for the real state.
  int? _preview;

  /// Upgrades unlocked on this screen, and the latest, to celebrate it.
  int _unlocks = 0;
  UpgradeEffect? _lastUnlocked;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _unlock(BuildContext context) async {
    final effect = widget.owned.nextUpgrade;
    final unlocked = await runGameAction(
      context,
      () => widget.controller.unlockNextUpgrade(widget.owned, element: _element),
    );
    if (!unlocked || !mounted) return;
    setState(() => _preview = null);
    // Back up to the character, then celebrate.
    if (_scroll.hasClients && _scroll.offset > 0) {
      await _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
    if (mounted) {
      setState(() {
        _unlocks++;
        _lastUnlocked = effect;
      });
    }
  }

  List<UpgradeEffect> get _shownEffects {
    final preview = _preview;
    return preview == null ? widget.owned.shown : widget.owned.path.sublist(0, preview + 1);
  }

  ElementKind? get _shownElement =>
      _preview == null ? widget.owned.element : widget.owned.element ?? _element;

  @override
  Widget build(BuildContext context) {
    final owned = widget.owned;
    final card = owned.card;
    final textTheme = Theme.of(context).textTheme;
    return SessionBuilder(
      listenable: widget.controller,
      builder: (context) => Scaffold(
        appBar: AppBar(
          title: Text(card.subject),
          actions: [ReportDrawingButton(card), DownloadDrawingButton.card(card)],
        ),
        body: ListView(
          controller: _scroll,
          padding: const EdgeInsets.all(24),
          children: [
            Center(
              child: UnlockCelebration(
                count: _unlocks,
                color: card.rarity.color,
                label: '${_lastUnlocked?.label ?? 'Upgrade'} unlocked!',
                child: Hero(
                  tag: 'standee-${card.id}',
                  child: Standee(
                    card: card,
                    width: 220,
                    effects: _shownEffects,
                    element: _shownElement,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _preview == null
                    ? const SizedBox(height: 40)
                    : InputChip(
                        key: ValueKey(_preview),
                        avatar: const Icon(Icons.visibility_rounded),
                        label: Text('Previewing up to ${owned.path[_preview!].label}'),
                        onDeleted: () => setState(() => _preview = null),
                        onPressed: () => setState(() => _preview = null),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Nameplate(name: card.subject, title: card.title, rarity: card.rarity),
                    const SizedBox(height: 8),
                    Text(
                      '${card.prompt} · drawn by ${card.artist} · owned ×${owned.copies}'
                      '${widget.controller.isResting(owned) ? ' · resting, ${widget.controller.backOn(widget.controller.restDaysLeft(owned))}' : ''}',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(child: Text('Upgrades', style: textTheme.titleMedium)),
                        Chip(
                          avatar: const Icon(Icons.upgrade_rounded),
                          label: Text(
                            '${owned.upgradePoints} duplicate${owned.upgradePoints == 1 ? '' : 's'}',
                            style: owned.upgradePoints < 0
                                ? TextStyle(color: Theme.of(context).colorScheme.error)
                                : null,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Every upgrade costs more duplicates than the one before, '
                      '${owned.costs.fold(0, (a, b) => a + b)} to unlock them all.'
                      '${widget.controller.isMockup ? ' In the mockup you can unlock everything on credit.' : ''}',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    for (final (i, effect) in owned.path.indexed) _node(context, effect, i),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _node(BuildContext context, UpgradeEffect effect, int index) {
    final owned = widget.owned;
    final colors = Theme.of(context).colorScheme;
    final unlocked = owned.has(effect);
    final isNext = owned.nextUpgrade == effect;
    final elementLabel = effect == UpgradeEffect.element && owned.element != null
        ? ' (${owned.element!.name})'
        : '';
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                Expanded(
                  child: VerticalDivider(
                    color: index == 0 ? Colors.transparent : colors.outlineVariant,
                    thickness: 2,
                  ),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: unlocked ? owned.card.rarity.color : colors.surfaceContainerHighest,
                    boxShadow: unlocked
                        ? [BoxShadow(color: owned.card.rarity.color, blurRadius: 10)]
                        : null,
                  ),
                  child: Icon(
                    unlocked ? Icons.check_rounded : Icons.lock_outline_rounded,
                    size: 16,
                    color: unlocked ? Colors.white : null,
                  ),
                ),
                Expanded(
                  child: VerticalDivider(
                    color: index == owned.path.length - 1
                        ? Colors.transparent
                        : colors.outlineVariant,
                    thickness: 2,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${effect.label}$elementLabel',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      if (!unlocked)
                        Text(
                          '${owned.costs[index]} ×',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      if (!unlocked) const Icon(Icons.copy_all_rounded, size: 16),
                      if (unlocked)
                        Tooltip(
                          message: owned.hidden.contains(effect)
                              ? 'Show ${effect.label}'
                              : 'Hide ${effect.label}',
                          child: Switch(
                            value: !owned.hidden.contains(effect),
                            onChanged: (shown) => runGameAction(
                              context,
                              () => widget.controller.setEffectShown(owned, effect, shown: shown),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (isNext &&
                      owned.upgradePoints < owned.costs[index] &&
                      owned.upgradePoints >= 0) ...[
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: owned.upgradePoints / owned.costs[index],
                      color: owned.card.rarity.color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    Text(
                      '${owned.upgradePoints}/${owned.costs[index]} duplicates',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                  Text(effect.description, style: Theme.of(context).textTheme.bodySmall),
                  if (!unlocked)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () =>
                            setState(() => _preview = _preview == index ? null : index),
                        icon: Icon(
                          _preview == index
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                        ),
                        label: Text(_preview == index ? 'Stop preview' : 'Preview'),
                      ),
                    ),
                  if (effect == UpgradeEffect.element)
                    // The row measures its height intrinsically, which leaves
                    // out the selector's tap target padding.
                    SizedBox(
                      height: 48,
                      child: SegmentedButton<ElementKind>(
                        segments: [
                          for (final element in ElementKind.values)
                            ButtonSegment(
                              value: element,
                              label: Text(element.name),
                              icon: Icon(Icons.circle, size: 12, color: elementColor(element)),
                            ),
                        ],
                        // Before unlocking, the choice previews the element;
                        // afterwards, it changes it for free.
                        selected: {owned.element ?? _element},
                        onSelectionChanged: (selection) => owned.element == null
                            ? setState(() {
                                _element = selection.first;
                                _preview ??= index;
                              })
                            : runGameAction(
                                context,
                                () => widget.controller.changeElement(owned, selection.first),
                              ),
                      ),
                    ),
                  if (effect == UpgradeEffect.element && owned.element != null)
                    Text(
                      'Change it any time, for free.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (isNext) ...[
                    const SizedBox(height: 8),
                    BusyButton(
                      onPressed: !widget.controller.canUpgrade(owned)
                          ? null
                          : () => _unlock(context),
                      style: FilledButton.styleFrom(backgroundColor: AppPalette.victory),
                      icon: const Icon(Icons.lock_open_rounded),
                      child: Text(switch (owned.costs[index]) {
                        final cost when owned.upgradePoints >= cost =>
                          'Unlock ($cost ${cost == 1 ? 'duplicate' : 'duplicates'})',
                        final cost when widget.controller.isMockup => 'Unlock on credit ($cost)',
                        final cost => 'Needs ${cost - max(owned.upgradePoints, 0)} more',
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
