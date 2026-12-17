import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../rules/daily_loop.dart';
import '../rules/trading_post.dart';
import '../widgets/card_art.dart';
import '../widgets/sketch_canvas.dart';
import 'ranking_detail_screen.dart';

/// The album's entries you have, one at a time, starting at [initial]:
/// each with all its details ([AlbumDetails]). The arrows, swiping and the
/// ← → keys step to the one before or after, in the album's order.
class AlbumDetailScreen extends StatefulWidget {
  const AlbumDetailScreen({super.key, required this.entries, required this.initial, required this.weekOf});

  /// The entries that open ([AlbumEntry.opens]), in the album's order.
  final List<AlbumEntry> entries;
  final int initial;

  /// The week number of a week's last day, like [GameSession.weekOf].
  final int Function(int day) weekOf;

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
            onPageChanged: (index) => setState(() => _index = index),
            itemBuilder: (context, index) => AlbumDetails(entry: widget.entries[index], weekOf: widget.weekOf),
          ),
        ),
      ),
    );
  }
}

/// An album entry you have, with all its details: its number and kind, its
/// drawing (tap it for full screen), its nameplate, with a card's stars
/// colored by where they come from, and its details: like the Arena's
/// (who drew it, when, its theme, who wrote its prompt, its standing in its
/// week's Arena, everyone's and by your votes) and the campaign's (its
/// rarity, its stars). A setup drawing shows only who drew it and its
/// rarity.
class AlbumDetails extends StatelessWidget {
  const AlbumDetails({super.key, required this.entry, required this.weekOf});

  final AlbumEntry entry;
  final int Function(int day) weekOf;

  /// What it is: "Gold card · Boss", "Arena winner, 1st (Legend)",
  /// "Weekly hero (Hero)" or "Setup drawing (Basic)".
  static String kindText(AlbumEntry entry) => switch (entry.kind) {
    AlbumKind.card => [
      '${entry.cardRarity?.label ?? CardRarity.common.label} card',
      if (entry.role case final role?) role.label,
    ].join(' · '),
    AlbumKind.hero => switch (entry.crown) {
      AlbumCrown.arena => 'Arena winner, ${_ordinal(entry.crownPlace ?? 1)} (${entry.rarity?.label})',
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

  /// Its stars by where they come from: "11 ★: 3 drawn, 6 boost, 2 Arena".
  static String starsText(ChallengerStars parts) =>
      '${parts.total} ★: ${parts.own} drawn, ${parts.boost} boost, ${parts.arena} Arena';

  @override
  Widget build(BuildContext context) {
    final card = entry.card!;
    final textTheme = Theme.of(context).textTheme;
    final starter = entry.kind == AlbumKind.starter;
    final parts = entry.starParts;
    final everyone = entry.arena;
    final yours = entry.arenaMine;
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
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => FullScreenDrawing(card: card)),
                  ),
                  child: Semantics(
                    button: true,
                    label: 'Show the drawing full screen',
                    child: CardboardCard(child: SketchView(card.sketch)),
                  ),
                ),
                const SizedBox(height: 12),
                Nameplate(
                  name: card.subject,
                  title: card.title,
                  rarity: parts == null ? entry.rarity ?? card.rarity : null,
                  enemyStars: parts,
                ),
                const SizedBox(height: 12),
                Text(
                  '${entry.label} · ${kindText(entry)}',
                  style: textTheme.titleMedium?.copyWith(color: color),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                DetailLine(icon: Icons.brush_rounded, label: 'Drawn by', value: entry.own ? 'You' : card.artist),
                if (starter)
                  DetailLine(icon: Icons.star_rounded, label: 'Rarity', value: (entry.rarity ?? card.rarity).label)
                else ...[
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
                  DetailLine(icon: Icons.landscape_rounded, label: 'Theme', value: (entry.theme ?? card.scenery).label),
                  DetailLine(
                    icon: Icons.edit_note_rounded,
                    label: 'Prompt by',
                    value: switch (entry.promptAuthor) {
                      null => 'default',
                      final author when entry.defaultPrompt => '$author (default)',
                      final author => author,
                    },
                  ),
                  if (parts != null) ...[
                    DetailLine(
                      icon: Icons.style_rounded,
                      label: 'Rarity',
                      value: entry.cardRarity?.label ?? CardRarity.ofStars(parts.total).label,
                    ),
                    DetailLine(icon: Icons.star_rounded, label: 'Stars in its world', value: starsText(parts)),
                  ] else
                    DetailLine(icon: Icons.star_rounded, label: 'Rarity', value: (entry.rarity ?? card.rarity).label),
                  DetailLine(
                    icon: Icons.emoji_events_rounded,
                    label: 'Arena',
                    value: switch ((entry.crown, everyone)) {
                      (AlbumCrown.week, _) => 'Not in the Arena: a weekly hero',
                      (AlbumCrown.arena, _) => 'Arena winner (${entry.rarity?.label})',
                      (_, final everyone?) when everyone.qualified => 'Place ${everyone.place} in the Arena',
                      (_, final everyone?) => 'Not ranked: ${everyone.matchups} of ${Arena.minMatchups} matchups',
                      (_, null) => 'Not in the Arena',
                    },
                  ),
                  if (everyone != null) ...[
                    DetailLine(
                      icon: Icons.percent_rounded,
                      label: 'Beats an average drawing',
                      value: everyone.beatsAverageText,
                    ),
                    DetailLine(icon: Icons.leaderboard_rounded, label: 'Rating', value: everyone.ratingText),
                    DetailLine(
                      icon: Icons.how_to_vote_rounded,
                      label: 'Matchups',
                      value: everyone.matchups == 0 ? 'none' : 'Won ${everyone.record}',
                    ),
                    DetailLine(
                      icon: Icons.groups_rounded,
                      label: 'Opponents',
                      value: switch (everyone.opponentsPercent) {
                        final percent? => 'won $percent%',
                        null => 'none',
                      },
                    ),
                    DetailLine(
                      icon: Icons.person_rounded,
                      label: 'Your votes',
                      value: switch (yours) {
                        null => 'Your drawing',
                        final yours when yours.qualified =>
                          '#${yours.place} · beats an average drawing ${yours.beatsAverageText}',
                        _ => 'Not voted on',
                      },
                      children: [
                        if (yours != null && yours.qualified)
                          Text(
                            'Rating ${yours.ratingText} · you picked it ${yours.record} times',
                            style: textTheme.bodyMedium,
                          ),
                      ],
                    ),
                  ],
                ],
                DetailLine(
                  icon: Icons.collections_bookmark_rounded,
                  label: 'Yours',
                  value: entry.copies == 1 ? '1 copy' : '${entry.copies} copies',
                ),
                if (entry.kind != AlbumKind.card)
                  Text('Not tradeable', style: textTheme.labelMedium, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
