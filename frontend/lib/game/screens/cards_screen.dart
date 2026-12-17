import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/trading_card_tile.dart';

/// The card album (`docs/concept/trading-post.md`): every card of every
/// week that reached the Trading Post, its crowned heroes and the setup
/// drawings, each with its number (`#season-number`), by day, the newest
/// first or the oldest. The ones you have show with their drawing, the
/// others as blanks with their number and name.
class CardsScreen extends StatefulWidget {
  const CardsScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<CardsScreen> createState() => _CardsScreenState();
}

class _CardsScreenState extends State<CardsScreen> {
  List<AlbumEntry>? _album;
  bool _loading = true;
  bool _newestFirst = true;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final album = await runGameQuery(context, widget.controller.cardAlbum);
    if (!mounted) return;
    setState(() {
      _album = album ?? _album;
      _loading = false;
    });
  }

  String _header(AlbumDay day) {
    if (day.season == 0) return 'Season 0 · Setup drawings';
    return [
      'Season ${day.season}',
      'Week ${widget.controller.weekOf(day.week)}',
      'Day ${day.day}',
      if (day.theme case final theme?) theme.label,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final album = _album;
    final text = Theme.of(context).textTheme;
    final seasons = <int, (int, int)>{};
    for (final entry in album ?? const <AlbumEntry>[]) {
      final (owned, all) = seasons[entry.season] ?? (0, 0);
      seasons[entry.season] = (owned + (entry.owned ? 1 : 0), all + 1);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cards'),
        actions: [
          IconButton(
            icon: Icon(_newestFirst ? Icons.arrow_downward : Icons.arrow_upward),
            tooltip: _newestFirst ? 'Newest first' : 'Oldest first',
            onPressed: () => setState(() => _newestFirst = !_newestFirst),
          ),
        ],
      ),
      body: _loading && album == null
          ? const Center(child: CircularProgressIndicator())
          : album == null || album.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No cards yet. Open a pack at the Trading Post every day: its cards show here.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      [
                        'Collected ${album.where((e) => e.owned).length} of ${album.length}',
                        for (final MapEntry(key: season, value: (owned, all)) in seasons.entries)
                          'Season $season: $owned of $all',
                      ].join(' · '),
                      style: text.bodyMedium,
                    ),
                  ),
                ),
                for (final day in AlbumDay.group(album, newestFirst: _newestFirst)) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          Expanded(child: Text(_header(day), style: text.titleMedium)),
                          Text(
                            '${day.entries.where((e) => e.owned).length}/${day.entries.length}',
                            style: text.labelLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid.builder(
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 170,
                        // Room for the number, titles on two lines and the
                        // card's label.
                        mainAxisExtent: 384,
                        crossAxisSpacing: 12,
                        mainAxisSpacing: 12,
                      ),
                      itemCount: day.entries.length,
                      itemBuilder: (context, index) =>
                          AlbumTile(entry: day.entries[index], week: widget.controller.weekOf(day.entries[index].week)),
                    ),
                  ),
                ],
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ],
            ),
    );
  }
}

/// An album entry: its number, then the card if you have it, a crowned
/// hero or setup drawing in its rarity's frame, or a blank with its name.
class AlbumTile extends StatelessWidget {
  const AlbumTile({super.key, required this.entry, required this.week});

  final AlbumEntry entry;

  /// Its week number.
  final int week;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final card = entry.card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          entry.label,
          style: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Expanded(
          child: switch ((entry.kind, card)) {
            (_, null) => _Blank(entry: entry),
            (AlbumKind.card, final card?) => TradingCardTile(
              card: TradingCard(
                id: card.id,
                card: card,
                week: entry.week,
                day: entry.day,
                role: entry.role ?? CardRole.enemy,
                stars: entry.stars ?? 0,
                rarity: entry.cardRarity ?? CardRarity.common,
                theme: entry.theme ?? card.scenery,
              ),
              week: week,
              copies: entry.copies,
            ),
            (_, final card?) => _Crowned(entry: entry, card: card),
          },
        ),
      ],
    );
  }
}

/// A card you don't have yet: only its number and name.
class _Blank extends StatelessWidget {
  const _Blank({required this.entry});

  final AlbumEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faint = theme.colorScheme.onSurface.withValues(alpha: 0.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: faint, width: 1.5),
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(entry.label, style: theme.textTheme.headlineSmall?.copyWith(color: faint)),
            const SizedBox(height: 8),
            Text(
              entry.title,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if (entry.subject case final subject?)
              Text(
                subject,
                style: theme.textTheme.labelSmall?.copyWith(color: faint),
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }
}

/// A crowned hero or setup drawing you have: not a card, it doesn't trade.
class _Crowned extends StatelessWidget {
  const _Crowned({required this.entry, required this.card});

  final AlbumEntry entry;
  final CharacterCard card;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rarity = entry.rarity ?? card.rarity;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: rarity.color, width: 3),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Standee(card: card, width: 110),
                if (entry.copies > 1)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: Chip(
                      label: Text('×${entry.copies}'),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Nameplate(name: card.subject, title: card.title, compact: true),
            const SizedBox(height: 4),
            Text(
              '${rarity.label} · ${entry.kind == AlbumKind.hero ? 'Hero' : 'Setup drawing'}',
              style: text.labelMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            Text('Not tradeable · by ${card.artist}', style: text.labelSmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
