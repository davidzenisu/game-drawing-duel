import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/campaign.dart';
import '../rules/daily_loop.dart';
import '../rules/upgrades.dart';
import '../widgets/session_builder.dart';
import '../widgets/card_art.dart';
import '../widgets/fight_stage.dart';
import '../widgets/game_action.dart';
import '../widgets/hold_still.dart';
import '../widgets/themed_background.dart';
import '../widgets/ticket_chip.dart';
import 'fight_replay_screen.dart';
import 'ranking_detail_screen.dart';

/// The color of a medal worth [stars]: bronze, silver, gold.
Color medalColor(int stars) => switch (stars) {
  1 => const Color(0xFFCD7F32),
  2 => const Color(0xFFA8B2C1),
  _ => AppPalette.rarityLegend,
};

/// A medal's icon: filled in its color once [earned], else a dim outline in
/// [unearned], so an earned silver can't pass for one still to win.
Icon medalIcon(
  CampaignMedal medal, {
  required bool earned,
  required Color unearned,
  double? size,
}) => Icon(
  earned ? Icons.military_tech_rounded : Icons.military_tech_outlined,
  size: size,
  color: earned ? medalColor(medal.stars) : unearned,
);

/// The campaign (`docs/concept/campaign.md`): every finished week as a
/// world, newest first.
class CampaignScreen extends StatefulWidget {
  const CampaignScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late Future<List<CampaignWorld>> _worlds = widget.controller.campaignWorlds();

  Future<void> _open(CampaignWorld world) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorldScreen(controller: widget.controller, world: world),
      ),
    );
    if (mounted) setState(() => _worlds = widget.controller.campaignWorlds());
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Campaign'),
        actions: [
          ListenableBuilder(
            listenable: c,
            builder: (_, _) => TicketChip(tickets: c.tickets, stars: c.stars),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: FutureBuilder(
        future: _worlds,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text("The campaign didn't load: ${snapshot.error}"));
          }
          final worlds = snapshot.data;
          if (worlds == null) return const Center(child: CircularProgressIndicator());
          final text = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Every finished week becomes a world: one stage per theme against its challengers, harder '
                        'stage by stage. In a stage, each hero fights once.',
                        style: text.bodyMedium,
                      ),
                      const SizedBox(height: 16),
                      SharedHeroCard(controller: c),
                      const SizedBox(height: 8),
                      if (worlds.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              '${_nextWorldText(c)} '
                              'A week without challengers left gets none.',
                            ),
                          ),
                        ),
                      for (final world in worlds)
                        _WorldCard(world: world, onTap: () => _open(world)),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The hero you share with the other players, for them to borrow as a
/// supporting hero, with a button to pick it or another, or none.
class SharedHeroCard extends StatelessWidget {
  const SharedHeroCard({super.key, required this.controller});

  final GameSession controller;

  Future<void> _pick(BuildContext context) async {
    final current = controller.campaignSharing.yours?.hero.card.id;
    final picked = await showModalBottomSheet<({OwnedCard? hero})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Text('Share a hero', style: Theme.of(context).textTheme.titleMedium),
            Expanded(
              child: HeroGrid(
                heroes: controller.collection,
                selected: (owned) => owned.card.id == current,
                onTap: (context, owned) => Navigator.of(context).pop((hero: owned)),
              ),
            ),
            if (current != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop((hero: null)),
                  child: const Text('Share none'),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await runGameQuery(context, () => controller.shareCampaignHero(picked.hero), sends: true);
  }

  @override
  Widget build(BuildContext context) => SessionBuilder(
    listenable: controller,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      final shared = controller.campaignSharing.yours?.hero;
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (shared != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Standee(
                    card: shared.card,
                    width: 56,
                    effects: shared.shown,
                    element: shared.element,
                    still: true,
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Icon(Icons.handshake_rounded, size: 32),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Your shared hero', style: text.titleSmall),
                    Text(
                      shared == null
                          ? 'None shared yet.'
                          : '${shared.card.subject}, ${shared.card.title}',
                      style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'The other players can borrow it for a stage. Their first clear of a stage with it gets you '
                      '${Campaign.supportStars} ★, a gift on your notification board.',
                      style: text.bodySmall,
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: () => _pick(context),
                        child: Text(shared == null ? 'Share' : 'Change'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _WorldCard extends StatelessWidget {
  const _WorldCard({required this.world, required this.onTap});

  final CampaignWorld world;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // A strip of its stages' sceneries, easiest first.
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  for (final stage in world.stages)
                    Expanded(
                      child: ThemedBackground(theme: stage.theme, child: const SizedBox.expand()),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(world.subtitle, style: text.labelSmall),
                        Text(
                          world.title,
                          style: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${world.stagesCleared} of ${world.stages.length} stages cleared · '
                          '${world.medalsEarned} of ${world.stages.length * CampaignMedal.values.length} medals · '
                          '${world.cardPacksWon} of ${world.stages.length} card packs',
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (world.cleared) const Icon(Icons.verified_rounded, color: AppPalette.victory),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// When the first world still to come opens: a week's, once its Arena, held
/// the week after it, is decided.
String _nextWorldText(GameSession c) {
  final thisWeek = c.weekOf(c.day);
  final (week, opensOn) = thisWeek == 0
      ? (0, c.nextWeekStart + Arena.votingDays)
      : (thisWeek - 1, c.nextWeekStart);
  return "Week $week's world opens on ${c.dayLabel(opensOn)}, once its Arena is decided.";
}

/// A world's stages, easiest first: each opens once the one before is
/// cleared.
class WorldScreen extends StatefulWidget {
  const WorldScreen({super.key, required this.controller, required this.world});

  final GameSession controller;
  final CampaignWorld world;

  @override
  State<WorldScreen> createState() => _WorldScreenState();
}

class _WorldScreenState extends State<WorldScreen> {
  late CampaignWorld _world = widget.world;

  Future<void> _open(CampaignStage stage) async {
    final world = await Navigator.of(context).push(
      MaterialPageRoute<CampaignWorld>(
        builder: (_) => StageScreen(controller: widget.controller, world: _world, stage: stage),
      ),
    );
    if (world != null && mounted) setState(() => _world = world);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final world = _world;
    return Scaffold(
      appBar: AppBar(
        title: Text('Week ${world.number}'),
        actions: [
          ListenableBuilder(
            listenable: c,
            builder: (_, _) => TicketChip(tickets: c.tickets, stars: c.stars),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    world.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(
                      context,
                    ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'The challengers of week ${world.number}, frozen with the win rates of their Arena.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  WorldWinRates(world: world),
                  const SizedBox(height: 16),
                  for (final stage in world.stages)
                    _StageCard(
                      stage: stage,
                      progress: world.progressOf(stage),
                      open: world.isOpen(stage),
                      onTap: () => _open(stage),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.stage,
    required this.progress,
    required this.open,
    required this.onTap,
  });

  final CampaignStage stage;
  final StageProgress progress;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final card = Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: open ? onTap : null,
        child: SizedBox(
          height: 124,
          child: ThemedBackground(
            theme: stage.theme,
            child: Container(
              // A shade over the scenery keeps the text readable.
              color: Colors.black.withValues(alpha: open ? 0.35 : 0.6),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          stage.subtitle,
                          style: text.labelSmall?.copyWith(color: Colors.white70),
                        ),
                        Text(
                          stage.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          open
                              ? '${stage.fights.length} fight${stage.fights.length == 1 ? '' : 's'}'
                                    '${stage.ability == null ? '' : ' · Boss: ${stage.ability!.label}'}'
                              : 'Clear stage ${stage.number - 1} first',
                          style: text.labelSmall?.copyWith(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        open
                            ? progress.cleared
                                  ? Icons.check_circle_rounded
                                  : Icons.play_circle_fill_rounded
                            : Icons.lock_rounded,
                        color: progress.cleared ? AppPalette.victory : Colors.white,
                        size: 32,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MedalRow(earned: progress.medals),
                          const SizedBox(width: 4),
                          CardPackIcon(won: progress.cardPackWon, unwon: Colors.white24),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return card;
  }
}

/// A grid of heroes to tap: each one's standee with its upgrades, its
/// stars (and the [starChange] it gets, if any), who it portrays and its
/// title, or a [label] instead. The [selected] ones have a border, the
/// [blocked] ones are dimmed.
class HeroGrid extends StatelessWidget {
  const HeroGrid({
    super.key,
    required this.heroes,
    required this.onTap,
    this.selected = _never,
    this.blocked = _never,
    this.starChange,
    this.label,
  });

  final List<OwnedCard> heroes;
  final void Function(BuildContext context, OwnedCard hero) onTap;
  final bool Function(OwnedCard hero) selected;
  final bool Function(OwnedCard hero) blocked;
  final int Function(OwnedCard hero)? starChange;
  final String? Function(OwnedCard hero)? label;

  static bool _never(OwnedCard _) => false;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: const EdgeInsets.all(16),
    // Every hero built at once, so their pictures are made right away
    // rather than while scrolling to them.
    scrollCacheExtent: const ScrollCacheExtent.pixels(5000),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 130,
      mainAxisExtent: 210,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
    ),
    itemCount: heroes.length,
    itemBuilder: (context, index) {
      final owned = heroes[index];
      final change = starChange?.call(owned) ?? 0;
      return InkWell(
        // No ripple: it repaints the whole sheet for every frame it spreads; the
        // border shows the pick.
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(12),
        onTap: () => onTap(context, owned),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected(owned) ? Theme.of(context).colorScheme.primary : Colors.transparent,
              width: 3,
            ),
          ),
          child: Opacity(
            opacity: blocked(owned) ? 0.4 : 1,
            child: Column(
              children: [
                Standee(
                  card: owned.card,
                  width: 90,
                  effects: owned.shown,
                  element: owned.element,
                  still: true,
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StarRow(rarity: owned.card.rarity, size: 12),
                      if (change != 0) ...[
                        const SizedBox(width: 4),
                        StarChangeBadge(change: change),
                      ],
                    ],
                  ),
                ),
                Text(owned.card.subject, overflow: TextOverflow.ellipsis),
                Text(
                  label?.call(owned) ?? owned.card.title,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The win rates of a world, compactly: every pair of players whose
/// portraits clearly won their Arena matchups, with the extra stars it gives.
class WorldWinRates extends StatelessWidget {
  const WorldWinRates({super.key, required this.world});

  final CampaignWorld world;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rates = [
      for (final r in world.winRates.rates)
        if (r.extraStars > 0) r,
    ]..sort((a, b) => a.player.name.compareTo(b.player.name));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.percent_rounded, size: 18),
                const SizedBox(width: 6),
                Text('Win rates of this world', style: text.titleSmall),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              rates.isEmpty
                  ? 'None: no player clearly won their Arena matchups against another.'
                  : "From the Arena of week ${world.number}'s challengers. A hero of the first player gets the stars "
                        'against a challenger portraying the second, and the other way round.',
              style: text.bodySmall,
            ),
            if (rates.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in rates)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      label: Text('${r.player.name} +${r.extraStars} ★ vs ${r.against.name}'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A stage's card pack, a single one for all three of its medals: in color
/// once won, else a dim outline.
class CardPackIcon extends StatelessWidget {
  const CardPackIcon({super.key, required this.won, required this.unwon, this.size = 20});

  final bool won;
  final Color unwon;
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    won ? Icons.card_giftcard_rounded : Icons.card_giftcard_outlined,
    color: won ? AppPalette.rarityLegend : unwon,
    size: size,
    semanticLabel: won ? 'Card pack won' : 'Card pack not won yet',
  );
}

/// A stage's three medals, the earned ones in color.
class MedalRow extends StatelessWidget {
  const MedalRow({super.key, required this.earned, this.size = 20});

  final Set<CampaignMedal> earned;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final medal in CampaignMedal.values)
        medalIcon(medal, earned: earned.contains(medal), unearned: Colors.white24, size: size),
    ],
  );
}

/// A stage: its fights, weakest first and the boss last, with the stars
/// they bring, its medals, and the theme's other challengers to look at.
/// Pops with the world after it.
class StageScreen extends StatefulWidget {
  const StageScreen({
    super.key,
    required this.controller,
    required this.world,
    required this.stage,
  });

  final GameSession controller;
  final CampaignWorld world;
  final CampaignStage stage;

  @override
  State<StageScreen> createState() => _StageScreenState();
}

class _StageScreenState extends State<StageScreen> {
  late CampaignWorld _world = widget.world;

  CampaignStage get _stage => widget.stage;
  StageProgress get _progress => _world.progressOf(_stage);

  Future<void> _fight() async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute<CampaignFightResult>(
        builder: (_) =>
            CampaignFightScreen(controller: widget.controller, world: _world, stage: _stage),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _world = result.world);
    if (result.cleared) await _showCleared(result);
  }

  Future<void> _retry() async {
    final world = await runGameQuery(
      context,
      () => widget.controller.campaignRetry(_world, _stage),
      sends: true,
    );
    if (world != null && mounted) setState(() => _world = world);
  }

  /// Picks the supporting hero of the next attempt among the other
  /// players' shared heroes, or none.
  Future<void> _pickSupport() async {
    final sharing = widget.controller.campaignSharing;
    final current = _progress.support;
    final picked = await showModalBottomSheet<({SharedHero? support})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Borrow a hero', style: Theme.of(context).textTheme.titleMedium),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(
                'It fights as one of yours in this attempt, once per stage like any hero.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (sharing.others.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Nobody shares a hero yet.')),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final shared in sharing.others)
                    ListTile(
                      enabled: !shared.owned,
                      selected: shared.owner.id == current?.owner.id,
                      leading: _SmallStandee(hero: shared.hero),
                      title: Text("${shared.owner.name}'s hero"),
                      subtitle: Text(
                        shared.owned
                            ? "You own ${shared.hero.card.subject}, ${shared.hero.card.title}: borrow one you don't have."
                            : '${shared.hero.card.subject}, ${shared.hero.card.title}',
                      ),
                      trailing: StarRow(rarity: shared.hero.card.rarity, size: 12),
                      onTap: () => Navigator.of(context).pop((support: shared)),
                    ),
                ],
              ),
            ),
            if (current != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop((support: null)),
                  child: const Text('No supporting hero'),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final world = await runGameQuery(
      context,
      () => widget.controller.campaignSupport(_world, _stage, picked.support),
      sends: true,
    );
    if (world != null && mounted) setState(() => _world = world);
  }

  Future<void> _showCleared(CampaignFightResult result) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.emoji_events_rounded, size: 48, color: AppPalette.rarityLegend),
      title: const Text('Stage cleared!'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (result.pulls > 0)
            Text('+${result.pulls} pull${result.pulls == 1 ? '' : 's'} for the first clear'),
          for (final medal in result.medals)
            ListTile(
              dense: true,
              leading: Icon(Icons.military_tech_rounded, color: medalColor(medal.stars)),
              title: Text(medal.name(_stage)),
              trailing: Text('+${medal.stars} ★'),
            ),
          if (result.cardPack)
            const ListTile(
              dense: true,
              leading: Icon(Icons.card_giftcard_rounded),
              title: Text("+1 card pack: you've earned all three medals"),
              subtitle: Text(
                "The stage's only pack, of this world's cards, waiting at the Trading Post",
              ),
            ),
          if (result.pulls == 0 && result.medals.isEmpty) const Text('No new medals this time.'),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final stage = _stage;
    final progress = _progress;
    final text = Theme.of(context).textTheme;
    final next = progress.failed ? null : progress.attempt.length;
    return PopScope<CampaignWorld>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_world);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Stage ${stage.number}'),
          actions: [
            ListenableBuilder(
              listenable: c,
              builder: (_, _) => TicketChip(tickets: c.tickets, stars: c.stars),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: ListView(
          children: [
            SizedBox(
              height: 290,
              child: ThemedBackground(
                theme: stage.theme,
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    Text(
                      stage.subtitle,
                      style: text.labelMedium?.copyWith(
                        color: Colors.white,
                        shadows: const [Shadow(blurRadius: 6)],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        stage.title,
                        textAlign: TextAlign.center,
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          shadows: const [Shadow(blurRadius: 6)],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.all(12),
                        children: [
                          for (final (i, foe) in stage.fights.indexed)
                            _FoeTile(
                              foe: foe,
                              boss: i == stage.fights.length - 1,
                              state: i < progress.attempt.length
                                  ? (progress.attempt[i].fightersWin
                                        ? _FoeState.won
                                        : _FoeState.lost)
                                  : i == next
                                  ? _FoeState.next
                                  : _FoeState.waiting,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (progress.failed) ...[
                        Text(
                          '${progress.attempt.last.challenger.subject} won: this attempt is over. Try again with '
                          'every hero back.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        BusyButton(
                          onPressed: _retry,
                          icon: const Icon(Icons.replay_rounded),
                          child: const Text('Try again'),
                        ),
                      ] else ...[
                        Text(
                          progress.attempt.isEmpty
                              ? (progress.cleared
                                    ? 'Cleared! Play it again for the medals you miss.'
                                    : 'Win all ${stage.fights.length} fights in a row. Each hero fights once in '
                                          'this stage.')
                              : '${progress.attempt.length} of ${stage.fights.length} won · '
                                    '${progress.used.length} hero${progress.used.length == 1 ? '' : 'es'} used',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _fight,
                          icon: const Icon(Icons.sports_martial_arts_rounded),
                          label: Text(
                            next == stage.fights.length - 1
                                ? 'Fight the boss'
                                : 'Fight ${next! + 1} of ${stage.fights.length}',
                          ),
                        ),
                        if (progress.attempt.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          BusyButton.text(onPressed: _retry, child: const Text('Start over')),
                        ],
                      ],
                      if (progress.support != null || progress.canPickSupport) ...[
                        const SizedBox(height: 16),
                        _SupportCard(
                          support: progress.support,
                          onPick: progress.canPickSupport ? _pickSupport : null,
                        ),
                      ],
                      if (stage.ability case final ability?) ...[
                        const SizedBox(height: 16),
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.auto_awesome_rounded, size: 32),
                            title: Text('Boss ability: ${ability.label}'),
                            subtitle: Text(ability.description),
                          ),
                        ),
                      ],
                      // To check against the challengers ahead.
                      const SizedBox(height: 8),
                      WorldWinRates(world: _world),
                      const SizedBox(height: 24),
                      Text('Medals', style: text.titleMedium),
                      for (final medal in CampaignMedal.values)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: medalIcon(
                            medal,
                            earned: progress.medals.contains(medal),
                            unearned: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.24),
                            size: 32,
                          ),
                          title: Text(medal.name(stage)),
                          subtitle: Text(medal.goal(stage)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (progress.medals.contains(medal)) ...[
                                Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: medalColor(medal.stars),
                                  semanticLabel: 'Earned',
                                ),
                                const SizedBox(width: 4),
                              ],
                              Text('${medal.stars} ★'),
                            ],
                          ),
                        ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CardPackIcon(
                          won: progress.cardPackWon,
                          unwon: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.24),
                          size: 32,
                        ),
                        title: const Text('Card pack: all three medals'),
                        subtitle: const Text(
                          "One pack of this world's cards at the Trading Post, only once you've "
                          'earned all three medals: none for one or two',
                        ),
                        trailing: progress.cardPackWon
                            ? const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: AppPalette.rarityLegend,
                                    semanticLabel: 'Won',
                                  ),
                                  SizedBox(width: 4),
                                  Text('Won'),
                                ],
                              )
                            : Text(
                                '${progress.medals.length} of ${CampaignMedal.values.length} medals',
                              ),
                      ),
                      if (stage.gallery.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text('Also drawn in ${stage.theme.label}', style: text.titleMedium),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final entry in stage.gallery)
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => RankingDetailScreen(entry: entry),
                                  ),
                                ),
                                child: SizedBox(
                                  width: 96,
                                  child: Column(
                                    children: [
                                      Standee(card: entry.card, width: 80),
                                      Text(entry.card.subject, overflow: TextOverflow.ellipsis),
                                      Text(
                                        entry.card.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: text.labelSmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The supporting hero of the current attempt, or that none is picked,
/// with a button to pick one before the attempt's first fight ([onPick]).
class _SupportCard extends StatelessWidget {
  const _SupportCard({required this.support, required this.onPick});

  final SharedHero? support;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final hero = support?.hero;
    return Card(
      child: ListTile(
        leading: hero == null
            ? const Icon(Icons.handshake_rounded, size: 32)
            : _SmallStandee(hero: hero),
        title: Text(
          support == null ? 'Supporting hero: none' : "Supporting hero: ${support!.owner.name}'s",
        ),
        subtitle: Text(
          hero == null
              ? "Borrow a hero another player shares for this attempt, before its first fight."
              : '${hero.card.subject}, ${hero.card.title}. '
                    '${onPick == null ? 'Locked in for this attempt.' : 'It fights as one of yours, once per stage.'}',
        ),
        trailing: onPick == null
            ? null
            : TextButton(onPressed: onPick, child: Text(support == null ? 'Borrow' : 'Change')),
      ),
    );
  }
}

/// A hero's standee, small enough for a list tile.
class _SmallStandee extends StatelessWidget {
  const _SmallStandee({required this.hero});

  final OwnedCard hero;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    height: 48,
    child: FittedBox(
      child: Standee(
        card: hero.card,
        width: 40,
        effects: hero.shown,
        element: hero.element,
        still: true,
      ),
    ),
  );
}

enum _FoeState { won, lost, next, waiting }

class _FoeTile extends StatelessWidget {
  const _FoeTile({required this.foe, required this.boss, required this.state});

  final CampaignFight foe;
  final bool boss;
  final _FoeState state;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ring = switch (state) {
      _FoeState.won => AppPalette.victory,
      _FoeState.lost => AppPalette.defeat,
      _FoeState.next => Colors.white,
      _FoeState.waiting => Colors.transparent,
    };
    return Container(
      width: 112 + 40.0 * (foe.foes.length - 1),
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ring, width: 3),
      ),
      child: Column(
        children: [
          Text(
            boss ? 'BOSS' : '',
            style: text.labelSmall?.copyWith(
              color: AppPalette.rarityLegend,
              fontWeight: FontWeight.w900,
            ),
          ),
          Expanded(
            child: FittedBox(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, f) in foe.foes.indexed)
                    Padding(
                      padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
                      child: Standee(card: f.card, width: i == 0 ? 72 : 50),
                    ),
                ],
              ),
            ),
          ),
          Text(
            foe.names,
            overflow: TextOverflow.ellipsis,
            style: text.labelLarge?.copyWith(color: Colors.white),
          ),
          Text(
            '${foe.stars} ★',
            style: text.labelSmall?.copyWith(color: AppPalette.star, fontWeight: FontWeight.w800),
          ),
          if (state == _FoeState.won || state == _FoeState.lost)
            Icon(
              state == _FoeState.won ? Icons.check_rounded : Icons.close_rounded,
              size: 16,
              color: state == _FoeState.won ? AppPalette.victory : AppPalette.defeat,
            ),
        ],
      ),
    );
  }
}

/// The next fight of a stage: pick up to four heroes of different players
/// that haven't fought in this attempt. The challenger's stars are known, so
/// it's a puzzle; win rates are the world's, frozen. Pops with what the
/// fight did, after it played out.
class CampaignFightScreen extends StatefulWidget {
  const CampaignFightScreen({
    super.key,
    required this.controller,
    required this.world,
    required this.stage,
  });

  final GameSession controller;
  final CampaignWorld world;
  final CampaignStage stage;

  @override
  State<CampaignFightScreen> createState() => _CampaignFightScreenState();
}

class _CampaignFightScreenState extends State<CampaignFightScreen> {
  final List<OwnedCard> _picked = [];

  /// While the roster is open over the stage, the stage holds still (see
  /// [HoldStill]), so only the roster takes frames.
  bool _rosterOpen = false;

  StageProgress get _progress => widget.world.progressOf(widget.stage);

  /// The attempt's supporting hero: it fights as one of yours.
  OwnedCard? get _borrowed => _progress.support?.hero;
  int get _index => _progress.attempt.length;
  CampaignFight get _foe => widget.stage.fights[_index];

  /// The boss's ability, in the boss fight.
  CampaignAbility? get _ability =>
      _index == widget.stage.fights.length - 1 ? widget.stage.ability : null;

  /// The heroes a team takes at most here.
  int get _maxFighters => FightSetup.maxFighters;

  /// The fight [_picked] would be, to show its stars before locking in.
  FightSetup? get _preview => _picked.isEmpty
      ? null
      : Campaign.fight(
          id: 'preview',
          owner: widget.controller.you,
          day: widget.controller.day,
          world: widget.world,
          fight: _foe,
          fighters: _picked,
          ability: _ability,
        );

  /// The stars [owned] changes, against every challenger of the fight:
  /// its win-rate stars minus theirs against it, and
  /// what the boss's ability takes for it alone (Shield: only theirs).
  int _starChange(OwnedCard owned) {
    final rates = widget.world.winRates;
    final mine = owned.card.subject;
    final subjects = [for (final f in _foe.foes) f.card.subject];
    final winRates = subjects.fold(
      0,
      (sum, s) => sum + rates.extraStars(mine, s) - rates.extraStars(s, mine),
    );
    final theirs = subjects.fold(0, (sum, s) => sum + rates.extraStars(s, mine));
    return (_ability == CampaignAbility.shield ? -theirs : winRates) +
        (_ability?.heroStars(owned.card, theirs: theirs) ?? 0);
  }

  /// Why [owned] can't be picked right now, or null: a short label for its
  /// card and the reason, shown when it's tapped.
  ({String label, String reason})? _blocked(OwnedCard owned) {
    if (_picked.contains(owned)) return null;
    final subject = owned.card.subject;
    if (_progress.used.contains(owned.card.id)) {
      return (
        label: 'Fought this stage',
        reason:
            '${owned.card.title} already fought in this attempt: each hero fights once per stage. Start over to '
            'have every hero back.',
      );
    }
    if (_foe.foes.any((f) => f.card.subject == subject)) {
      return (
        label: '$subject is a challenger',
        reason:
            "$subject is a challenger of this fight: your heroes can't portray the challengers' players.",
      );
    }
    if (_picked.any((o) => o.card.subject == subject)) {
      return (
        label: '$subject is in your team',
        reason:
            'Your team already has a hero portraying $subject: pick heroes of different players.',
      );
    }
    if (_picked.length >= _maxFighters) {
      return (
        label: 'Team full',
        reason: 'Your team has $_maxFighters heroes already: take one out first.',
      );
    }
    return null;
  }

  /// Says why [owned] can't be picked in a message that goes away by
  /// itself, or with the next tap anywhere, like a sent hurry's.
  void _explain(BuildContext context, String reason) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(reason),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _openRoster() async {
    setState(() => _rosterOpen = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          void toggle(OwnedCard owned) {
            setState(() => _picked.contains(owned) ? _picked.remove(owned) : _picked.add(owned));
            setSheetState(() {});
          }

          // The supporting hero first, and the heroes that already fought
          // this attempt last.
          final used = _progress.used;
          final heroes = [?_borrowed, ...widget.controller.collection];
          final roster = [
            ...heroes.where((o) => !used.contains(o.card.id)),
            ...heroes.where((o) => used.contains(o.card.id)),
          ];
          // Its own messenger, so the messages show above the sheet; any tap
          // dismisses the one showing.
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: ScaffoldMessenger(
              child: Builder(
                builder: (context) => Listener(
                  onPointerDown: (_) => ScaffoldMessenger.of(context).hideCurrentSnackBar(),
                  child: Scaffold(
                    backgroundColor: Colors.transparent,
                    body: Column(
                      children: [
                        Text(
                          'Your heroes · ${_picked.length}/$_maxFighters picked',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Expanded(
                          child: HeroGrid(
                            heroes: roster,
                            selected: _picked.contains,
                            blocked: (owned) => _blocked(owned) != null,
                            starChange: _starChange,
                            label: (owned) =>
                                _blocked(owned)?.label ??
                                (identical(owned, _borrowed)
                                    ? "${_progress.support!.owner.name}'s hero"
                                    : null),
                            onTap: (context, owned) => switch (_blocked(owned)) {
                              final blocked? => _explain(context, blocked.reason),
                              null => toggle(owned),
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Done'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (mounted) setState(() => _rosterOpen = false);
  }

  Future<void> _lockIn() async {
    final c = widget.controller;
    final result = await runGameQuery(
      context,
      () => c.campaignFight(widget.world, widget.stage, _picked),
      sends: true,
    );
    if (result == null || !mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => FightReplayScreen(fight: result.fight)));
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final foe = _foe;
    final preview = _preview;
    final number = _progress.attempt.length + 1;
    final fighters = [for (final o in _picked) FighterEntry.fromOwned(o)];
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          number == stage.fights.length ? 'The boss' : 'Fight $number of ${stage.fights.length}',
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: HoldStill(
              still: _rosterOpen,
              child: FightStage(
                theme: stage.theme,
                challenger: foe.lead.card,
                companions: [for (final f in foe.foes.skip(1)) f.card],
                challengerStars: [for (final f in foe.foes) f.starParts],
                fighters: fighters,
                showEmptySlots: true,
                onSlotTap: (_) => _openRoster(),
                starChanges: [for (final o in _picked) _starChange(o)],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_ability case final ability?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        'Boss ability: ${ability.label}. ${ability.description}',
                        textAlign: TextAlign.center,
                        style: text.labelLarge,
                      ),
                    ),
                  Text(
                    preview == null
                        ? 'Beat ${foe.stars} ★ with heroes of different players: ties go to the challenger.'
                        : 'Your ${preview.fighterTotal} ★ against ${preview.challengerTotal} ★'
                              '${preview.challengerExtraStars > 0 ? ' (+${preview.challengerExtraStars} from win rates)' : ''}'
                              ': ${preview.fightersWin ? 'a win' : 'a loss'}.',
                    textAlign: TextAlign.center,
                    style: preview == null
                        ? null
                        : text.titleSmall?.copyWith(
                            color: preview.fightersWin ? AppPalette.victory : AppPalette.defeat,
                            fontWeight: FontWeight.w800,
                          ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openRoster,
                          icon: const Icon(Icons.groups_rounded),
                          label: const Text('Heroes'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: BusyButton(
                          onPressed: _picked.isEmpty ? null : _lockIn,
                          icon: const Icon(Icons.lock_rounded),
                          child: Text('Fight ${_picked.length}/$_maxFighters'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
