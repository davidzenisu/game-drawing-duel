import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/season_recap.dart';
import '../rules/seasons.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/sketch_canvas.dart';
import 'ranking_detail_screen.dart';

/// A finished season's recap ([SeasonRecap]): its highlights, its season
/// champions with every player's totals and trophies, and week by week what
/// it crowned and its worlds' bosses, each drawing opening its details.
/// Nothing to play and nothing to win. Opens on the latest finished season;
/// earlier ones are a tap away.
class SeasonRecapScreen extends StatefulWidget {
  const SeasonRecapScreen({super.key, required this.controller, this.season});

  final GameSession controller;

  /// The season to open; the latest finished one by default.
  final int? season;

  @override
  State<SeasonRecapScreen> createState() => _SeasonRecapScreenState();
}

class _SeasonRecapScreenState extends State<SeasonRecapScreen> {
  late int _season = widget.season ?? widget.controller.recapSeasons.last;
  SeasonRecap? _recap;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final season = _season;
    final recap = await runGameQuery(context, () => widget.controller.seasonRecap(season));
    if (!mounted || season != _season) return;
    setState(() {
      _recap = recap ?? _recap;
      _loading = false;
    });
  }

  void _pick(int season) {
    setState(() {
      _season = season;
      _recap = null;
    });
    _load();
  }

  void _open(RecapCard card, String what) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RecapCardScreen(card: card, what: what),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final recap = _recap;
    final seasons = widget.controller.recapSeasons;
    return Scaffold(
      appBar: AppBar(
        title: Text('Season $_season recap'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: recap == null || recap.season != _season
          ? Center(
              child: _loading
                  ? const CircularProgressIndicator()
                  : const Text("The recap couldn't be loaded."),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (seasons.length > 1) ...[
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final s in seasons)
                                ChoiceChip(
                                  label: Text('Season $s'),
                                  selected: s == _season,
                                  onSelected: (_) => _pick(s),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],
                        _Intro(recap: recap),
                        const SizedBox(height: 16),
                        _Highlights(recap: recap, onOpen: _open),
                        const SizedBox(height: 24),
                        _Section('Season champions'),
                        for (final stat in PlayerStatKind.values)
                          _StatTile(recap: recap, stat: stat),
                        const SizedBox(height: 24),
                        _Section('Week by week'),
                        for (final week in recap.weeks)
                          _WeekCard(controller: widget.controller, week: week, onOpen: _open),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({required this.recap});

  final SeasonRecap recap;

  @override
  Widget build(BuildContext context) {
    final season = recap.season;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.auto_awesome_rounded, color: AppPalette.rarityLegend),
        title: Text('Season $season is over'),
        subtitle: Text(
          'Weeks ${Seasons.firstWeek(season)} to ${Seasons.lastWeek(season)}: '
          'the heroes it crowned, its bosses and who did best. '
          'Nothing to win, just a look back.',
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );
}

class _Highlights extends StatelessWidget {
  const _Highlights({required this.recap, required this.onOpen});

  final SeasonRecap recap;
  final void Function(RecapCard card, String what) onOpen;

  @override
  Widget build(BuildContext context) {
    final boosted = recap.mostBoosted;
    final wins = recap.mostWins;
    if (boosted == null && wins == null) return const SizedBox.shrink();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (boosted != null)
          Expanded(
            child: _HighlightCard(
              title: 'Most boosted',
              detail: '+${boosted.value} ★',
              card: boosted.card,
              onTap: () => onOpen(boosted.card, 'Most boosted challenger: +${boosted.value} ★'),
            ),
          ),
        if (boosted != null && wins != null) const SizedBox(width: 12),
        if (wins != null)
          Expanded(
            child: _HighlightCard(
              title: 'Most wins',
              detail: '${wins.value} ${wins.value == 1 ? 'fight' : 'fights'} won',
              card: wins.card,
              onTap: () => onOpen(wins.card, 'The hero with the most wins: ${wins.value}'),
            ),
          ),
      ],
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({
    required this.title,
    required this.detail,
    required this.card,
    required this.onTap,
  });

  final String title;
  final String detail;
  final RecapCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 8),
              SizedBox(width: 140, child: CardboardCard(child: SketchView(card.card.sketch))),
              const SizedBox(height: 8),
              Text(
                card.card.title,
                style: textTheme.titleSmall,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '${card.card.subject} · by ${card.card.artist}',
                style: textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(detail, style: textTheme.titleSmall?.copyWith(color: AppPalette.rarityLegend)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A stat's season champions, opening every player's total and trophies.
class _StatTile extends StatelessWidget {
  const _StatTile({required this.recap, required this.stat});

  final SeasonRecap recap;
  final PlayerStatKind stat;

  @override
  Widget build(BuildContext context) {
    final champions = recap.championsOf(stat);
    final ranked = [...recap.players]
      ..sort((a, b) => (b.statOf(stat)?.value ?? 0).compareTo(a.statOf(stat)?.value ?? 0));
    final best = ranked.firstOrNull?.statOf(stat)?.value ?? 0;
    final unit = stat == PlayerStatKind.busyStreak ? 'days in a row' : stat.unit;
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.emoji_events_rounded, color: AppPalette.rarityLegend),
        title: Text(stat.label),
        subtitle: Text(
          champions.isEmpty
              ? 'No champion'
              : '${champions.map((p) => p.name).join(', ')} · $best $unit',
        ),
        children: [
          for (final p in ranked)
            if (p.statOf(stat) case final s?)
              ListTile(
                dense: true,
                leading: s.champion
                    ? const Icon(Icons.workspace_premium_rounded, color: AppPalette.rarityLegend)
                    : const SizedBox(width: 24),
                title: Text(p.player.isYou ? '${p.player.name} (you)' : p.player.name),
                subtitle: Text(
                  s.trophies == 0
                      ? 'No trophies'
                      : '${s.trophies} ${s.trophies == 1 ? 'trophy' : 'trophies'}',
                ),
                trailing: Text('${s.value} $unit'),
              ),
        ],
      ),
    );
  }
}

/// A week: its weekly heroes, its Arena's winners and its world's bosses.
class _WeekCard extends StatelessWidget {
  const _WeekCard({required this.controller, required this.week, required this.onOpen});

  final GameSession controller;
  final RecapWeek week;
  final void Function(RecapCard card, String what) onOpen;

  static String _place(int? place) => switch (place) {
    1 => '1st',
    2 => '2nd',
    3 => '3rd',
    final place? => '${place}th',
    null => '',
  };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tiles = [
      for (final h in week.heroes) (h, 'Weekly hero'),
      for (final h in week.arena) (h, 'Arena ${_place(h.place)}'),
      for (final b in week.bosses) (b, 'Boss · ${b.stage ?? ''}'),
    ];
    // A week's Arena is decided and its world opens the Monday after its
    // Arena's week of votes.
    final comes = week.arena.isEmpty && week.world == null
        ? 'Its Arena winners and bosses come on ${controller.dayLabel(week.day + 8)}.'
        : null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Week ${week.week}', style: textTheme.titleMedium),
            if (week.world case final world?) Text(world, style: textTheme.bodySmall),
            const SizedBox(height: 8),
            if (tiles.isEmpty)
              Text(comes ?? 'Nothing crowned this week.', style: textTheme.bodyMedium)
            else
              SizedBox(
                height: 168,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: tiles.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final (card, what) = tiles[i];
                    return _RecapTile(card: card, label: what, onTap: () => onOpen(card, what));
                  },
                ),
              ),
            if (comes != null && tiles.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(comes, style: textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecapTile extends StatelessWidget {
  const _RecapTile({required this.card, required this.label, required this.onTap});

  final RecapCard card;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$label: ${card.card.title}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 100,
          child: Column(
            children: [
              CardboardCard(child: SketchView(card.card.sketch)),
              const SizedBox(height: 4),
              Text(
                label,
                style: textTheme.labelSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                card.card.subject,
                style: textTheme.labelMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A drawing of the recap: big (tap it for full screen), what got it there,
/// who drew it, when, its theme and who wrote its prompt.
class RecapCardScreen extends StatelessWidget {
  const RecapCardScreen({super.key, required this.card, required this.what});

  final RecapCard card;

  /// What got it in the recap: "Weekly hero", "Arena 1st", "Boss · …".
  final String what;

  @override
  Widget build(BuildContext context) {
    final c = card.card;
    final textTheme = Theme.of(context).textTheme;
    final author = c.promptAuthor;
    return Scaffold(
      appBar: AppBar(title: Text(c.subject)),
      body: ListView(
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
                      MaterialPageRoute<void>(
                        fullscreenDialog: true,
                        builder: (_) => FullScreenDrawing(card: c),
                      ),
                    ),
                    child: Semantics(
                      button: true,
                      label: 'Show the drawing full screen',
                      child: CardboardCard(child: SketchView(c.sketch)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Nameplate(name: c.subject, title: c.title, rarity: c.rarity),
                  const SizedBox(height: 12),
                  Text(
                    [what, if (card.stars case final stars?) '$stars ★'].join(' · '),
                    style: textTheme.titleMedium?.copyWith(color: c.rarity.color),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  DetailLine(icon: Icons.brush_rounded, label: 'Drawn by', value: c.artist),
                  // A challenger; the most wins hero may be a setup drawing.
                  if (c.day > 0) ...[
                    DetailLine(
                      icon: Icons.calendar_today_rounded,
                      label: 'Drawn on',
                      value: 'Day ${c.day}',
                    ),
                    DetailLine(
                      icon: Icons.landscape_rounded,
                      label: 'Theme',
                      value: c.scenery.label,
                    ),
                    DetailLine(
                      icon: Icons.edit_note_rounded,
                      label: 'Prompt by',
                      value: author == null
                          ? 'default'
                          : c.premadePrompt
                          ? '$author (default)'
                          : author,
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
