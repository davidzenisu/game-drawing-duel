import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../rules/daily_loop.dart';
import '../rules/trading_post.dart';
import '../widgets/collectible_card.dart';
import '../widgets/report.dart';
import 'ranking_detail_screen.dart' show DetailLine;

/// The album's entries you have, one at a time, starting at [initial]:
/// each with all its details ([AlbumDetails]). The arrows, swiping and the
/// ← → keys step to the one before or after, in the album's order; with a
/// filter on, only through the ones that match it.
class AlbumDetailScreen extends StatefulWidget {
  const AlbumDetailScreen({
    super.key,
    required this.entries,
    required this.initial,
    required this.weekOf,
    this.onShown,
  });

  /// The entries that open ([AlbumEntry.opens]) and match the album's
  /// filter, in the album's order.
  final List<AlbumEntry> entries;
  final int initial;

  /// The week number of a week's last day, like [GameSession.weekOf].
  final int Function(int day) weekOf;

  /// Called with each entry stepped to.
  final ValueChanged<AlbumEntry>? onShown;

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  late final PageController _pages = PageController(initialPage: widget.initial);
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int index) {
    if (index < 0 || index >= widget.entries.length) return;
    _pages.animateToPage(index, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entries[_index];
    final last = widget.entries.length - 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(_index + 1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text('${entry.label} · ${entry.card?.subject ?? entry.subject ?? ''}'),
            actions: [
              if (entry.card case final card?) ReportDrawingButton(card),
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: 'Previous card',
                onPressed: _index > 0 ? () => _go(_index - 1) : null,
              ),
              Text('${_index + 1} / ${widget.entries.length}'),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: 'Next card',
                onPressed: _index < last ? () => _go(_index + 1) : null,
              ),
            ],
          ),
          body: PageView.builder(
            controller: _pages,
            itemCount: widget.entries.length,
            onPageChanged: (index) {
              setState(() => _index = index);
              widget.onShown?.call(widget.entries[index]);
            },
            itemBuilder: (context, index) =>
                AlbumDetails(entry: widget.entries[index], weekOf: widget.weekOf),
          ),
        ),
      ),
    );
  }
}

/// An album entry you have, with all its details: the card in full (tap
/// it to see it alone and tilt it, [FullScreenCard]), its number and
/// kind, and its details: like the Arena's
/// (who drew it, when, its theme, who wrote its prompt, its standing in its
/// week's Arena, everyone's and by your votes) and the campaign's (its
/// rarity, its stars). A setup drawing shows only who drew it and its
/// rarity.
class AlbumDetails extends StatelessWidget {
  const AlbumDetails({super.key, required this.entry, required this.weekOf});

  final AlbumEntry entry;
  final int Function(int day) weekOf;

  /// What it is: "Boss card", "Arena winner, 1st (Legend)", "Weekly hero
  /// (Hero)" or "Setup drawing (Basic)".
  static String kindText(AlbumEntry entry) => switch (entry.kind) {
    AlbumKind.card => '${(entry.cardRarity ?? CardRarity.dud).label} card',
    AlbumKind.hero => switch (entry.crown) {
      AlbumCrown.arena =>
        'Arena winner, ${_ordinal(entry.crownPlace ?? 1)} (${entry.rarity?.label})',
      AlbumCrown.week => 'Weekly hero (${entry.rarity?.label})',
      null => 'Crowned hero (${entry.rarity?.label})',
    },
    AlbumKind.starter => 'Setup drawing (${entry.rarity?.label})',
  };

  static String _ordinal(int place) => switch (place) {
    1 => '1st',
    2 => '2nd',
    3 => '3rd',
    _ => '${place}th',
  };

  /// How rare it is as a trading card: a card's type, its role in its
  /// world ("Dud", "Enemy", "Boss"); "Unavailable" for a crowned hero or
  /// setup drawing, which doesn't trade.
  static String rarityText(AlbumEntry entry) => switch (entry.kind) {
    AlbumKind.card => (entry.cardRarity ?? CardRarity.dud).label,
    _ => 'Unavailable',
  };

  /// A card's stars in its world, with its star marker's colour: "12 ★ ·
  /// Gold"; null for a hero or setup drawing.
  static String? starsText(AlbumEntry entry) => switch ((entry.kind, entry.stars)) {
    (AlbumKind.card, final stars?) => '$stars ★ · ${StarBand.of(stars).label}',
    _ => null,
  };

  /// What a hero or setup drawing is: its rarity ("Basic" to "Legend"); a
  /// card's type is its rarity ([rarityText]).
  static String typeText(AlbumEntry entry) => switch (entry.kind) {
    AlbumKind.card => (entry.role ?? CardRole.enemy).label,
    _ => (entry.rarity ?? entry.card?.rarity)?.label ?? '',
  };

  /// "5 of 14", or just "5" without the total.
  static String _of(int place, int? total) => total == null ? '$place' : '$place of $total';

  /// Its place in its week's Arena, always out of how many: "Place 5 of
  /// 14", "Arena winner (Legend) · 1 of 14", "Not ranked · 12 of 14 (3 of
  /// 5 matchups)", or "Not in the Arena: a weekly hero".
  static String arenaText(AlbumEntry entry) {
    final everyone = entry.arena;
    return switch ((entry.crown, everyone)) {
      (AlbumCrown.week, _) => 'Not in the Arena: a weekly hero',
      (AlbumCrown.arena, final everyone?) =>
        'Arena winner (${entry.rarity?.label}) · ${_of(everyone.place, entry.arenaTotal)}',
      (AlbumCrown.arena, null) => 'Arena winner (${entry.rarity?.label})',
      (_, final everyone?) when everyone.qualified =>
        'Place ${_of(everyone.place, entry.arenaTotal)}',
      (_, final everyone?) =>
        'Not ranked · ${_of(everyone.place, entry.arenaTotal)} '
            '(${everyone.matchups} of ${Arena.minMatchups} matchups)',
      (_, null) => 'Not in the Arena',
    };
  }

  /// Its place by your votes, out of how many: "4 of 12"; "Not voted on",
  /// or "Your drawing", which you never vote on.
  static String yourVotesText(AlbumEntry entry) => switch (entry.arenaMine) {
    null => 'Your drawing',
    final yours when yours.qualified => _of(yours.place, entry.arenaMineTotal),
    _ => 'Not voted on',
  };

  @override
  Widget build(BuildContext context) {
    final card = entry.card!;
    final textTheme = Theme.of(context).textTheme;
    final starter = entry.kind == AlbumKind.starter;
    final face = CardFace.ofEntry(entry, card, week: weekOf(entry.week));
    final color = switch (entry.kind) {
      AlbumKind.card => null,
      _ => entry.rarity?.color,
    };
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => FullScreenCard(face: face),
                        ),
                      ),
                      child: Semantics(
                        button: true,
                        label: 'Show the card full screen',
                        child: CollectibleCard(face: face),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${entry.label} · ${kindText(entry)}',
                  style: textTheme.titleMedium?.copyWith(color: color),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                DetailLine(
                  icon: Icons.brush_rounded,
                  label: 'Drawn by',
                  value: entry.own ? 'You' : card.artist,
                ),
                if (!starter) ...[
                  DetailLine(
                    icon: Icons.calendar_today_rounded,
                    label: 'Drawn on',
                    value: 'Day ${card.day} · fought on day ${entry.day}',
                  ),
                  DetailLine(
                    icon: Icons.date_range_rounded,
                    label: 'Season',
                    value: 'Season ${entry.season} · Week ${weekOf(entry.week)}',
                  ),
                  DetailLine(
                    icon: Icons.landscape_rounded,
                    label: 'Theme',
                    value: (entry.theme ?? card.scenery).label,
                  ),
                  DetailLine(
                    icon: Icons.edit_note_rounded,
                    label: 'Prompt by',
                    value: switch (entry.promptAuthor) {
                      null => 'default',
                      final author when entry.defaultPrompt => '$author (default)',
                      final author => author,
                    },
                  ),
                ],
                DetailLine(icon: Icons.style_rounded, label: 'Rarity', value: rarityText(entry)),
                if (starsText(entry) case final stars?)
                  DetailLine(icon: Icons.star_rounded, label: 'Stars', value: stars)
                else
                  DetailLine(icon: Icons.category_rounded, label: 'Type', value: typeText(entry)),
                if (!starter) ...[
                  DetailLine(
                    icon: Icons.emoji_events_rounded,
                    label: 'Arena',
                    value: arenaText(entry),
                  ),
                  if (entry.arena != null)
                    DetailLine(
                      icon: Icons.person_rounded,
                      label: 'Your votes',
                      value: yourVotesText(entry),
                    ),
                ],
                DetailLine(
                  icon: Icons.collections_bookmark_rounded,
                  label: 'Yours',
                  value: entry.copies == 1 ? '1 copy' : '${entry.copies} copies',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A card alone, as large as it fits: pointing at it, or dragging a finger
/// across it, tilts it ([TiltingCard]). Nothing scrolls here, so the drag
/// is the card's alone.
class FullScreenCard extends StatelessWidget {
  const FullScreenCard({super.key, required this.face});

  final CardFace face;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${face.number} · ${face.card.subject}', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            const margin = 24.0;
            final width = min(
              constraints.maxWidth - 2 * margin,
              (constraints.maxHeight - 2 * margin) * CollectibleCard.aspectRatio,
            );
            return Center(
              child: SizedBox(
                width: max(0, width),
                child: TiltingCard(
                  frame: face.frame,
                  child: CollectibleCard(face: face),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
