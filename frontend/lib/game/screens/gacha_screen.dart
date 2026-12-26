import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';

import '../rules/daily_loop.dart';
import '../rules/gacha.dart';
import '../game_session.dart';
import '../rules/models.dart';
import '../../theme/palette.dart';
import '../widgets/session_builder.dart';
import '../widgets/banner_art.dart';
import '../widgets/card_art.dart';
import '../widgets/countdown.dart';
import '../widgets/game_action.dart';
import '../widgets/hub_tile.dart';
import '../widgets/key_controls.dart';
import '../widgets/themed_background.dart';
import '../widgets/ticket_chip.dart';
import 'pool_screen.dart';
import 'pull_reveal_screen.dart';

/// Pulls on a banner of your choice, swiped through as big banners: the
/// standard one is always there, the weekly one opens once a finale crowns
/// weekly heroes, the Arena one once an Arena crowns its winners.
class GachaScreen extends StatefulWidget {
  const GachaScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<GachaScreen> createState() => _GachaScreenState();
}

class _GachaScreenState extends State<GachaScreen> {
  GameSession get controller => widget.controller;

  final _pages = PageController(viewportFraction: 0.9);
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// The open banners first, the weekly and Arena ones before the standard
  /// one, then the ones still locked.
  List<GachaBanner> get _banners => [
    for (final banner in const [GachaBanner.weekly, GachaBanner.arena, GachaBanner.standard])
      if (controller.bannerOpen(banner)) banner,
    for (final banner in const [GachaBanner.weekly, GachaBanner.arena])
      if (!controller.bannerOpen(banner)) banner,
  ];

  GachaBanner get _banner => _banners[_page];

  void _goTo(int page) => _pages.animateToPage(
    page,
    duration: const Duration(milliseconds: 350),
    curve: Curves.easeOutCubic,
  );

  bool _locked(GachaBanner banner) => !controller.bannerOpen(banner);

  /// The characters a banner shows off: this week's rate-up, or the standard
  /// banner's showcase of the week (see [StandardShowcase]), its legend
  /// replaced by the one you chose to rate up, if any.
  List<CharacterCard> _featured(GachaBanner banner) {
    final pool = banner.poolOf(controller.pool);
    switch (banner) {
      case GachaBanner.weekly || GachaBanner.arena:
        final rateUp = controller.rateUpOf(banner);
        return [
          for (final card in pool)
            if (rateUp.contains(card.id)) card,
        ]..sort((a, b) => b.rarity.stars.compareTo(a.rarity.stars));
      case GachaBanner.standard:
        // Speed mode sessions last a single week.
        final week = controller.server.isSpeed
            ? 0
            : StandardShowcase.week(controller.day, controller.theme);
        final showcase = StandardShowcase.of(pool, [
          for (final p in controller.server.players) p.name,
        ], week);
        final chosen = pool.where((card) => card.id == controller.standardRateUp).firstOrNull;
        if (chosen == null) return showcase;
        return [
          for (final card in showcase)
            if (card.rarity != Rarity.legend) card,
          chosen,
        ];
    }
  }

  /// When a closed banner opens at the earliest, once this week's finale or
  /// the next Arena is decided; nothing in speed mode, which has neither.
  String _opensOn(GachaBanner banner) => controller.server.isSpeed
      ? ''
      : ', on ${controller.dayLabel(banner == GachaBanner.arena ? controller.arenaDecidedOn : controller.nextWeekStart)}'
            ' at the earliest';

  String _caption(GachaBanner banner) {
    if (_locked(banner)) {
      return banner == GachaBanner.arena
          ? 'Opens once an Arena crowns its winners'
          : 'Opens once a finale crowns weekly heroes';
    }
    final beginner = controller.gachaStatus.beginnerPullsLeft;
    return switch (banner) {
      GachaBanner.standard when beginner != null => '★★★★ guaranteed in your next $beginner pulls',
      GachaBanner.standard when _chosenLegend != null => 'Your rate-up: ${_chosenLegend!.title}',
      GachaBanner.standard => 'The setup drawings and every crowned challenger',
      GachaBanner.weekly => switch (controller.weeklyHeroes) {
        [final hero] => 'This week\'s hero: ${hero.card.title}',
        [] => 'This week\'s rate-up',
        final heroes => 'This week\'s ${heroes.length} heroes',
      },
      GachaBanner.arena => switch (controller.arenaWinners) {
        [final winner] => 'This week\'s Arena winner: ${winner.card.title}',
        [] => 'This week\'s Arena rate-up',
        final winners => 'This week\'s ${winners.length} Arena winners',
      },
    };
  }

  /// The starter legend you rate up on the standard banner, if any.
  CharacterCard? get _chosenLegend =>
      controller.pool.where((card) => card.id == controller.standardRateUp).firstOrNull;

  /// The legend you chose and pulled since, which used your rate-up up.
  CharacterCard? get _pulledLegend =>
      controller.pool.where((card) => card.id == controller.standardRateUpPulled).firstOrNull;

  /// Asks which starter legend to rate up on the standard banner, then
  /// rates it up until you pull it.
  Future<void> _chooseRateUp(BuildContext context) async {
    final legend = await showDialog<CharacterCard>(
      context: context,
      builder: (context) => StandardRateUpDialog(legends: controller.starterLegends),
    );
    if (legend == null || !context.mounted) return;
    await runGameQuery(context, () => controller.chooseStandardRateUp(legend), sends: true);
  }

  /// Loads the new week's rate-up once the old one is over: new heroes, or
  /// a banner closed until some are crowned.
  Future<void> _refreshQuietly() async {
    try {
      await controller.refreshDay();
    } catch (_) {
      // The banner keeps showing until the next visit.
    }
    if (!mounted) return;
    setState(() => _page = _page.clamp(0, _banners.length - 1));
  }

  /// Asks before every pull, with what it spends: your pulls, and the stars
  /// that buy the ones you're short of.
  Future<void> _pull(BuildContext context, int count) async {
    final banner = _banner;
    final buy = controller.pullsToBuy(count);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => PullConfirmDialog(count: count, buy: buy),
    );
    if (confirmed != true || !context.mounted) return;
    final outcomes = await runGameQuery(
      context,
      () => controller.pull(count, banner: banner, topUp: buy > 0),
      sends: true,
    );
    if (outcomes == null || !context.mounted) return;
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (_, _, _) => PullRevealScreen(
          outcomes: outcomes,
          owned: {for (final o in controller.collection) o.card.id: o},
          banner: banner,
        ),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SessionBuilder(
      listenable: controller,
      builder: (context) {
        final gacha = controller.gachaStatus;
        final textTheme = Theme.of(context).textTheme;
        final banner = _banner;
        final weeklyOpen = controller.bannerOpen(GachaBanner.weekly);
        final canPull = !_locked(banner);
        final pool = banner.poolOf(controller.pool);
        final rates = pool.isEmpty
            ? GachaMachine.rates
            : GachaMachine.tierRates({for (final card in pool) card.rarity});
        // Text right on the day's scenery follows its brightness, not the
        // app's light or dark mode, like on the hub.
        final onScenery = controller.theme.isDark ? Colors.white : Colors.black87;
        final previous = _page > 0 ? () => _goTo(_page - 1) : null;
        final next = _page < _banners.length - 1 ? () => _goTo(_page + 1) : null;
        return KeyControls(
          onLeft: previous,
          onRight: next,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Summon'),
              actions: [
                TicketChip(tickets: controller.tickets, stars: controller.stars),
                const SizedBox(width: 12),
              ],
            ),
            body: ThemedBackground(
              theme: controller.theme,
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) => SizedBox(
                                    height: (constraints.maxWidth * 0.66).clamp(220.0, 320.0),
                                    // Swipe with a mouse too, on the web.
                                    child: ScrollConfiguration(
                                      behavior: ScrollConfiguration.of(
                                        context,
                                      ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                                      child: PageView(
                                        controller: _pages,
                                        onPageChanged: (page) => setState(() => _page = page),
                                        children: [
                                          for (final (index, option) in _banners.indexed)
                                            Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 6),
                                              child: AnimatedBuilder(
                                                animation: _pages,
                                                builder: (context, _) {
                                                  final page =
                                                      _pages.hasClients &&
                                                          _pages.position.haveDimensions
                                                      ? _pages.page!
                                                      : _page.toDouble();
                                                  return BannerArt(
                                                    banner: option,
                                                    featured: _locked(option)
                                                        ? const []
                                                        : _featured(option),
                                                    caption: _caption(option),
                                                    locked: _locked(option),
                                                    parallax: page - index,
                                                  );
                                                },
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (showsPagerArrows(context))
                                      PagerArrow.previous(
                                        onPressed: previous,
                                        tooltip: 'Previous banner',
                                        color: onScenery,
                                      ),
                                    for (final (index, option) in _banners.indexed)
                                      Semantics(
                                        button: true,
                                        label: '${option.label} banner',
                                        child: GestureDetector(
                                          onTap: () => _goTo(index),
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 250),
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 6,
                                            ),
                                            width: index == _page ? 24 : 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              color: index == _page
                                                  ? onScenery
                                                  : onScenery.withValues(alpha: 0.3),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (showsPagerArrows(context))
                                      PagerArrow.next(
                                        onPressed: next,
                                        tooltip: 'Next banner',
                                        color: onScenery,
                                      ),
                                  ],
                                ),
                                Text(
                                  switch (banner) {
                                    GachaBanner.standard =>
                                      'The characters drawn during the setup, every weekly hero and every Arena winner.'
                                          '${weeklyOpen ? '' : ' Swipe to see the weekly banner, which opens once a finale crowns weekly heroes${_opensOn(GachaBanner.weekly)}.'}',
                                    GachaBanner.weekly when !weeklyOpen =>
                                      'The same pool, with this week\'s rate-up. It opens once a finale crowns weekly heroes${_opensOn(banner)}.',
                                    GachaBanner.weekly =>
                                      'The same pool, with this week\'s rate-up.',
                                    GachaBanner.arena when _locked(banner) =>
                                      'The same pool, with the latest Arena winners rated up. It opens once the first '
                                          'Arena crowns its winners${_opensOn(banner)}.',
                                    GachaBanner.arena =>
                                      'The same pool, with the latest Arena winners rated up.',
                                  },
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodySmall?.copyWith(color: onScenery),
                                ),
                                // Below the banners, their dots and description, so
                                // they stay put when swiping to a banner without it.
                                // The standard banner's rate-up lasts until you pull it.
                                if (canPull &&
                                    banner != GachaBanner.standard &&
                                    controller.rateUpOf(banner).isNotEmpty)
                                  if (controller.rateUpEndsAt() case final endsAt?)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 10),
                                      child: Center(
                                        child: Countdown(
                                          endsAt: endsAt,
                                          format: Countdown.daysLeft,
                                          // The final day, with hours, minutes and seconds.
                                          urgentWithin: const Duration(days: 1),
                                          onDone: _refreshQuietly,
                                        ),
                                      ),
                                    ),
                                const SizedBox(height: 16),
                                if (canPull && controller.rateUpOf(banner).isNotEmpty) ...[
                                  _RateUpBanner(controller: controller, banner: banner),
                                  const SizedBox(height: 16),
                                ] else if (banner == GachaBanner.standard &&
                                    controller.canChooseStandardRateUp &&
                                    controller.starterLegends.isNotEmpty) ...[
                                  _ChooseRateUpCard(onChoose: () => _chooseRateUp(context)),
                                  const SizedBox(height: 16),
                                ] else if (banner == GachaBanner.standard &&
                                    _pulledLegend != null) ...[
                                  _RateUpUsedCard(legend: _pulledLegend!),
                                  const SizedBox(height: 16),
                                ],
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text('Rates', style: textTheme.titleMedium),
                                        const SizedBox(height: 8),
                                        for (final MapEntry(key: rarity, value: rate)
                                            in rates.entries)
                                          Row(
                                            children: [
                                              StarRow(rarity: rarity),
                                              const SizedBox(width: 8),
                                              Text(rarity.label),
                                              const Spacer(),
                                              Text('$rate%'),
                                            ],
                                          ),
                                        const Divider(height: 24),
                                        if (banner == GachaBanner.standard &&
                                            gacha.beginnerPullsLeft != null)
                                          Text(
                                            '★★★★ guaranteed within your next ${gacha.beginnerPullsLeft} standard pulls',
                                          ),
                                        Text(
                                          '★★★★ guaranteed within ${gacha.pullsUntilLegend} pulls on any banner',
                                        ),
                                        const SizedBox(height: 8),
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton.icon(
                                            onPressed: () => Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) => PoolScreen(
                                                  controller: controller,
                                                  banner: banner,
                                                ),
                                              ),
                                            ),
                                            icon: const Icon(Icons.visibility_outlined),
                                            label: const Text('See what you can pull'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Pinned below the scroll, so the pulls are always in
                  // reach, on every banner, however far down you are.
                  SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 552),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          child: Row(
                            children: [
                              Expanded(
                                child: PullButton(
                                  count: 1,
                                  onPressed: canPull && controller.canAffordPull(1)
                                      ? () => _pull(context, 1)
                                      : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: PullButton(
                                  count: 10,
                                  onPressed: canPull && controller.canAffordPull(10)
                                      ? () => _pull(context, 10)
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A banner's rate-up characters, shown on the weekly and Arena banners,
/// with each one's chance per pull.
class _RateUpBanner extends StatelessWidget {
  const _RateUpBanner({required this.controller, required this.banner});

  final GameSession controller;
  final GachaBanner banner;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final rateUp = controller.rateUpOf(banner);
    final featured = [
      for (final card in controller.pool)
        if (rateUp.contains(card.id)) card,
    ]..sort((a, b) => b.rarity.stars.compareTo(a.rarity.stars));
    final chances = GachaMachine.characterChances(controller.pool, rateUp);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              banner == GachaBanner.standard ? 'Your rate-up' : 'Rate up this week',
              style: textTheme.titleMedium,
            ),
            Text(
              banner == GachaBanner.standard
                  ? 'You chose this starter legend: when a pull here lands on a legend, it\'s this one '
                        '${GachaMachine.rateUp}% of the time, or every time if it\'s the only one. It lasts until '
                        'you pull it.'
                  : 'When a pull lands on their rarity, it\'s one of them ${GachaMachine.rateUp}% of the time, or '
                        'every time if they\'re the only one. '
                        '${banner == GachaBanner.arena ? 'New Arena winners take' : 'A new weekly hero takes'} over '
                        'every Monday.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final card in featured)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    StarRow(rarity: card.rarity, size: 14),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Titles wrap: a phone shows them in full.
                          Text(card.title, style: textTheme.labelLarge),
                          Text(card.subject, style: textTheme.labelSmall),
                        ],
                      ),
                    ),
                    Text('${percent(chances[card.id]!)} per pull', style: textTheme.labelMedium),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// On the standard banner, until you chose this week's rate-up: what it
/// does, and a button to choose it.
class _ChooseRateUpCard extends StatelessWidget {
  const _ChooseRateUpCard({required this.onChoose});

  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Choose your rate-up', style: textTheme.titleMedium),
            Text(
              'Pick one of the starter legends you don\'t own yet: when a pull here lands on a legend, it\'s '
              'that one ${GachaMachine.rateUp}% of the time, until you pull it. You can choose only once.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                onPressed: onChoose,
                icon: const Icon(Icons.trending_up_rounded),
                label: const Text('Choose a legend'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On the standard banner once you pulled the legend you chose: your
/// rate-up is used up.
class _RateUpUsedCard extends StatelessWidget {
  const _RateUpUsedCard({required this.legend});

  final CharacterCard legend;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Rate-up used', style: textTheme.titleMedium),
            Text(
              'You pulled ${legend.title}, the legend you chose: every legend is equally likely again.',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks which of the [legends] (the starter legends) to rate up on the
/// standard banner, saying it's chosen only once; pops the one
/// chosen, or null.
class StandardRateUpDialog extends StatefulWidget {
  const StandardRateUpDialog({super.key, required this.legends});

  final List<CharacterCard> legends;

  @override
  State<StandardRateUpDialog> createState() => _StandardRateUpDialogState();
}

class _StandardRateUpDialogState extends State<StandardRateUpDialog> {
  CharacterCard? _picked;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AlertDialog(
      title: const Text('Choose your rate-up ★★★★'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'You can choose only once: your pick stays rated up until you pull it, and can\'t be changed.',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final legend in widget.legends)
                    ListTile(
                      selected: legend.id == _picked?.id,
                      leading: Icon(
                        legend.id == _picked?.id
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      // Titles wrap: a phone shows them in full.
                      title: Text(legend.title),
                      subtitle: Text(legend.subject),
                      onTap: () => setState(() => _picked = legend),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          onPressed: _picked == null ? null : () => Navigator.of(context).pop(_picked),
          child: const Text('Rate up'),
        ),
      ],
    );
  }
}

/// A pull button ([count] pulls), with the summon button's look
/// ([SummonGlow]): its colors keep turning, sparkles drift up behind the
/// label and it glows. Pull ×1 is dimmer, so Pull ×10 stands out. Greyed
/// out without [onPressed], plain and still.
class PullButton extends StatefulWidget {
  const PullButton({super.key, required this.count, required this.onPressed});

  final int count;
  final VoidCallback? onPressed;

  @override
  State<PullButton> createState() => _PullButtonState();
}

class _PullButtonState extends State<PullButton> with SingleTickerProviderStateMixin {
  // A ×1 and a ×10 side by side turn at different speeds, so they don't
  // look like one band.
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.count == 1 ? 4600 : 3600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate();
  }

  @override
  void didUpdateWidget(PullButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate();
  }

  /// Turns while it can be pressed, unless the platform asks for less motion.
  void _animate() {
    final still = widget.onPressed == null || MediaQuery.disableAnimationsOf(context);
    if (still) {
      _shine.stop();
    } else if (!_shine.isAnimating) {
      _shine.repeat();
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final big = widget.count > 1;
    final label = Text(
      'Pull ×${widget.count}',
      style: const TextStyle(
        fontWeight: FontWeight.w900,
        letterSpacing: 0.5,
        shadows: [Shadow(color: Colors.black38, blurRadius: 4)],
      ),
    );
    final icon = Icon(big ? Icons.auto_awesome_rounded : Icons.auto_awesome_outlined);
    if (widget.onPressed == null) {
      return FilledButton.tonalIcon(
        onPressed: null,
        icon: icon,
        label: Text('Pull ×${widget.count}'),
      );
    }
    return SummonGlow(
      animation: _shine,
      radius: 24,
      bright: big,
      dim: !big,
      starSize: 9,
      starsAtTheEdges: true,
      child: FilledButton.icon(
        onPressed: widget.onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          shadowColor: Colors.transparent,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        icon: icon,
        label: label,
      ),
    );
  }
}

/// Asks before a pull of [count], with what it spends: your pulls, and
/// the stars that buy the [buy] you're short of ([StarRewards.pullPrice]
/// stars a pull).
class PullConfirmDialog extends StatelessWidget {
  const PullConfirmDialog({super.key, required this.count, required this.buy});

  final int count;
  final int buy;

  /// The pulls it spends out of yours.
  int get pulls => count - buy;

  /// The stars it spends.
  int get stars => buy * StarRewards.pullPrice;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    Widget cost(int amount, IconData icon, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$amount', style: textTheme.titleLarge),
          const SizedBox(width: 8),
          Icon(icon, color: color, semanticLabel: icon == Icons.star_rounded ? 'stars' : 'pulls'),
        ],
      ),
    );
    return AlertDialog(
      title: const Text('Pull heroes'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Do you want to use'),
          const SizedBox(height: 12),
          if (pulls > 0) cost(pulls, Icons.confirmation_number_rounded, AppPalette.ticket),
          if (stars > 0) cost(stars, Icons.star_rounded, AppPalette.star),
          const SizedBox(height: 12),
          Text('to pull $count ${count == 1 ? 'hero' : 'heroes'}?'),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Pull')),
      ],
    );
  }
}
