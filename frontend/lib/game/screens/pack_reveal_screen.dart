import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../platform/buzz.dart';
import '../rules/models.dart';
import '../rules/trading_post.dart';
import '../sound.dart';
import '../widgets/booster_pack.dart';
import '../widgets/collectible_card.dart';
import '../widgets/key_controls.dart';
import '../widgets/reveal_effects.dart';

/// How a card of [rarity] builds up, shakes and sounds as its pack opens:
/// a common card like a basic pull, a silver one like a hero, a gold one
/// like a legend.
Rarity revealRarity(CardRarity rarity) => switch (rarity) {
  CardRarity.common => Rarity.basic,
  CardRarity.silver => Rarity.hero,
  CardRarity.gold => Rarity.legend,
};

/// The colour a card's back glows in, and its reveal bursts in: its frame's.
Color _glowOf(TradingCard card) => CardFrame.of(card.rarity).gem;

/// What to do while the seam is still whole.
const ripHint = 'Swipe along the seam to rip it open';

/// How long the torn off strip takes to fly away.
const _flyTime = Duration(milliseconds: 450);

/// How long the cards take to come out of the pack and fan out.
const _outTime = Duration(milliseconds: 3000);

enum _Stage { rip, buildUp, out, reveal, results }

/// Full screen opening of a Trading Post pack, like a multi-pull's box: the
/// booster pack drops in, the player rips it open with a swipe along the
/// seam at its top, the light of the best card inside peeking out of the
/// tear. The strip flies off, the pack shakes harder the rarer its best card
/// and the cards slide up out of it and fan out face down, every back
/// glowing in its frame's colour. Each then flips into its collectible card
/// and bursts, gold ones out of a white flash, and it ends on an overview of
/// the pack.
class PackRevealScreen extends StatefulWidget {
  const PackRevealScreen({
    super.key,
    required this.cards,
    required this.weekOf,
    this.week,
    this.newCards = const {},
  });

  /// The pack's cards, in its order.
  final List<TradingCard> cards;

  /// The ones you didn't have before ([TradingPostCards.newlyOpened]), by
  /// [TradingCard.id]: they say so as they're revealed, and in the
  /// overview.
  final Set<String> newCards;

  /// A day's week number, for the cards' faces.
  final int Function(int day) weekOf;

  /// The week whose cards the pack holds, printed on its wrapper.
  final int? week;

  @override
  State<PackRevealScreen> createState() => _PackRevealScreenState();
}

class _PackRevealScreenState extends State<PackRevealScreen> with TickerProviderStateMixin {
  /// The pack dropping in and landing.
  late final _land = AnimationController(vsync: this, duration: landTime);

  /// The pack swaying gently while you rip it, and the hint along the seam.
  late final _sway = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..repeat();
  late final _rip = TapeCut(_buildUp);

  /// The torn off strip flying away.
  late final _fly = AnimationController(vsync: this, duration: _flyTime);

  /// Once ripped, the pack shakes like a box, for its best card.
  late final _charge = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 500 + 300 * revealRarity(_best.rarity).index),
  );

  /// The cards come out of the pack one after another, it sinks away, and
  /// they fan out while their backs light up.
  late final _out = AnimationController(vsync: this, duration: _outTime);
  Timer? _pause;
  var _stage = _Stage.rip;

  /// How long the seam shows, to rip it as far as the finger goes.
  double _seamLength = 200;

  /// The card in the spotlight: being revealed, or shown again.
  TradingCard? _spotlight;
  var _spotlightKey = GlobalKey<_CardRevealState>();

  /// While the cards are revealed one by one: how far it got.
  int? _revealing;

  /// The best card of the pack, whose light peeks out of the tear.
  late final TradingCard _best = widget.cards.reduce(
    (a, b) => a.rarity.index >= b.rarity.index ? a : b,
  );

  Rarity get _feel => revealRarity(_best.rarity);

  // The music steps back for the pack's own sounds.
  @override
  void initState() {
    super.initState();
    sound.duck();
    _charge.addStatusListener((status) {
      if (status == AnimationStatus.completed) _comeOut();
    });
    _out.addStatusListener((status) {
      // A moment to take in the colours before the reveals.
      if (status == AnimationStatus.completed) {
        _pause = Timer(const Duration(milliseconds: 700), _startReveals);
      }
    });
    thudOnLanding(_land);
    _land.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _toResults();
      });
    }
  }

  void _buildUp() {
    if (!mounted || _stage != _Stage.rip) return;
    setState(() => _stage = _Stage.buildUp);
    sound.boxShakes(_feel);
    _fly.forward();
    _charge.forward();
  }

  void _comeOut() {
    if (!mounted || _stage != _Stage.buildUp) return;
    setState(() => _stage = _Stage.out);
    // It opens with a heavy buzz, heavier the rarer the best card.
    buzz(openingBuzzFor(_feel));
    sound
      ..boxOpens(_feel)
      ..cardRises(_feel);
    _fly.value = 1;
    _out.forward();
  }

  void _startReveals() {
    if (!mounted || _stage != _Stage.out) return;
    _pause?.cancel();
    _sway.stop();
    setState(() => _stage = _Stage.reveal);
    _reveal(0);
  }

  void _reveal(int index) {
    if (!mounted || _stage != _Stage.reveal) return;
    if (index >= widget.cards.length) return _toResults();
    setState(() {
      _spotlight = widget.cards[index];
      _spotlightKey = GlobalKey();
      _revealing = index;
    });
  }

  void _toResults() {
    if (!mounted || _stage == _Stage.results) return;
    _pause?.cancel();
    _land.value = 1;
    _rip.skip();
    _fly.value = 1;
    _charge.stop();
    _out.stop();
    _sway.stop();
    setState(() {
      _stage = _Stage.results;
      _spotlight = _revealing = null;
    });
  }

  /// Shows a card again from the overview.
  void _inspect(TradingCard card) => setState(() {
    _spotlight = card;
    _spotlightKey = GlobalKey();
    _revealing = null;
  });

  /// The card in the spotlight is done: the next one, or back to the
  /// overview.
  void _next() {
    final index = _revealing;
    if (index == null) return setState(() => _spotlight = null);
    _reveal(index + 1);
  }

  void _close() => Navigator.of(context).pop();

  /// From the keyboard: rips the seam once the pack is down, then hurries
  /// along like a tap, and ends the overview like Done.
  void _advance() {
    final spotlight = _spotlightKey.currentState;
    if (_spotlight != null && spotlight != null) return spotlight.advance();
    switch (_stage) {
      case _Stage.rip:
        if (_land.isCompleted) {
          _rip.cutThrough(this, length: () => _seamLength, changed: () => setState(() {}));
        }
      case _Stage.results:
        _close();
      case _Stage.buildUp || _Stage.out || _Stage.reveal:
        _tap();
    }
  }

  /// Hurries the pack open and the cards out; while the seam is whole,
  /// swipes rip it.
  void _tap() {
    switch (_stage) {
      case _Stage.rip || _Stage.reveal || _Stage.results:
        return;
      case _Stage.buildUp:
        _charge.value = 1;
      case _Stage.out:
        _out.isAnimating ? _out.value = 1 : _startReveals();
    }
  }

  @override
  void dispose() {
    sound.unduck();
    _pause?.cancel();
    _rip.dispose();
    _land.dispose();
    _sway.dispose();
    _fly.dispose();
    _charge.dispose();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final results = _stage == _Stage.results;
    final ripping = _stage == _Stage.rip;
    final spotlight = _spotlight;
    final revealing = _revealing;
    return KeyControls(
      onRight: _advance,
      onConfirm: _advance,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Column(
                  children: [
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              results ? 'Your pack' : "Today's pack",
                              style: textTheme.titleLarge?.copyWith(color: Colors.white),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!results)
                            TextButton(
                              onPressed: _toResults,
                              child: const Text('Skip', style: TextStyle(color: Colors.white)),
                            ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                    Expanded(
                      child: results
                          ? _results()
                          : GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _tap,
                              // The seam can be ripped once the pack has landed.
                              onHorizontalDragStart: ripping
                                  ? (_) => setState(() => _rip.cutting = _land.isCompleted)
                                  : null,
                              onHorizontalDragUpdate: ripping
                                  ? (details) {
                                      if (_land.isCompleted) {
                                        setState(() => _rip.drag(details.delta.dx, _seamLength));
                                      }
                                    }
                                  : null,
                              onHorizontalDragEnd: ripping ? (_) => setState(_rip.release) : null,
                              child: AnimatedBuilder(
                                animation: Listenable.merge([_land, _sway, _fly, _charge, _out]),
                                builder: (context, _) => _opening(),
                              ),
                            ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: results
                          ? FilledButton(onPressed: _close, child: const Text('Done'))
                          : Text(
                              ripping ? ripHint : 'Tap to hurry',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: ripping ? 0.7 : 0.6),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              if (spotlight != null)
                Positioned.fill(
                  child: _CardReveal(
                    key: _spotlightKey,
                    face: CardFace.ofCard(spotlight, week: widget.weekOf(spotlight.week)),
                    glow: _glowOf(spotlight),
                    rarity: revealRarity(spotlight.rarity),
                    isNew: widget.newCards.contains(spotlight.id),
                    // Cards shown again from the overview are face up already.
                    animate: revealing != null,
                    progress: revealing == null
                        ? null
                        : '${revealing + 1} / ${widget.cards.length}',
                    onSkip: revealing == null ? null : _toResults,
                    onDone: _next,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The pack: dropping in, swaying while you rip it, shaking once it's
  /// ripped, then the cards coming out of it and fanning out as it sinks
  /// away.
  Widget _opening() {
    final cards = widget.cards;
    final count = cards.length;
    final t = _out.value;
    final charge = _charge.value;
    // Still once the cards come out.
    final settle = const Interval(0, 0.12).transform(t);
    double emerge(int i) {
      final start = 0.06 + 0.4 * i / count;
      return Interval(start, start + 0.2, curve: Curves.easeOutCubic).transform(t);
    }

    final sink = const Interval(0.48, 0.64, curve: Curves.easeInCubic).transform(t);
    final fan = const Interval(0.6, 0.86, curve: Curves.easeOutBack).transform(t);
    // All backs light up together, then pulse gently.
    final glow = const Interval(0.62, 0.9, curve: Curves.easeIn).transform(t);
    final pulse = 0.85 + 0.15 * sin(_sway.value * 2 * pi * 6);
    final swayAngle = _sway.value * 2 * pi;
    // It trembles while you rip, then shakes harder the rarer the best card.
    final shake =
        (_rip.cutting ? sin(swayAngle * 90) * (1 + 2 * _rip.progress) : 0.0) +
        (t == 0 ? buildUpShake(charge, _feel) : 0.0);
    final light = peekLight(_rip.progress, _glowOf(_best));
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = min(
          230.0,
          min(constraints.maxWidth * 0.6, constraints.maxHeight * 0.6 / BoosterPack.aspect),
        );
        final height = width * BoosterPack.aspect;
        // Pushed in as it shakes.
        final push = 1 + 0.1 * Curves.easeInOut.transform(charge);
        _seamLength = max(1, width * push);
        final cardWidth = width * 0.78;
        // The fan fits the screen's width.
        final fanWidth = min(width * 0.8, (constraints.maxWidth - 48) / (count * 0.62 + 0.38));
        final mid = (count - 1) / 2;
        final pack = Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..translateByDouble(
              shake,
              height * 0.18 + dropAt(_land.value) + sink * constraints.maxHeight,
              0,
              1,
            )
            ..rotateY(0.22 * sin(swayAngle) * (1 - settle))
            ..rotateX(0.08 * sin(2 * swayAngle) * (1 - settle))
            ..scaleByDouble(push, push, 1, 1),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Opacity(
                opacity: 1 - sink,
                child: BoosterPack(
                  width: width,
                  week: widget.week,
                  rip: _rip.progress,
                  fly: _fly.value,
                  leak: _rip.done ? 1 - glow * 0.5 : _rip.progress,
                  glow: light,
                ),
              ),
              if (_stage == _Stage.rip && _land.isCompleted) _seamHint(width, height),
            ],
          ),
        );
        // The cards: from deep in the pack, up out of its top, a little
        // spread, then down into the fan.
        Widget card(int i) {
          final e = emerge(i);
          // Where the pack is, pushed in as it was when it opened.
          final packAt = Offset(0, height * 0.18);
          final inside = packAt + Offset(0, height * 0.08) * push;
          final risen = packAt + Offset((i - mid) * width * 0.12, -height * 0.5) * push;
          final slot = Offset(
            (i - mid) * fanWidth * 0.62,
            (i - mid) * (i - mid) * fanWidth * 0.05 - height * 0.05,
          );
          final at = Offset.lerp(Offset.lerp(inside, risen, e), slot, fan)!;
          final scale = push + (fanWidth / cardWidth - push) * fan;
          final turn = (i - mid) * (0.05 * e * (1 - fan) + 0.1 * fan);
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translateByDouble(at.dx, at.dy, 0, 1)
              ..rotateZ(turn)
              ..scaleByDouble(scale, scale, 1, 1),
            child: SizedBox(
              width: cardWidth,
              // Only the glow tells the rarity, never the card.
              child: CollectibleCardBack(
                glow: _glowOf(cards[i]).withValues(alpha: (glow * pulse).clamp(0.0, 1.0)),
              ),
            ),
          );
        }

        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: RevealGlow(
                    color: _rip.done ? _glowOf(_best) : light,
                    intensity: (_rip.progress * 0.3 + charge * 0.2) * (1 - glow),
                    burst: 0,
                    sparkle: false,
                  ),
                ),
              ),
              // Out of the pack once they've started to come out.
              for (var i = 0; i < count; i++)
                if (emerge(i) > 0) card(i),
              if (sink < 1) pack,
            ],
          ),
        );
      },
    );
  }

  /// A finger sliding along the seam to show what to do until the rip
  /// starts, then at the tear, fading out as it gets going.
  Widget _seamHint(double width, double height) {
    final hint = (_sway.value * 4) % 1;
    final at = _rip.progress > 0 ? _rip.progress : Curves.easeInOut.transform(hint);
    return IgnorePointer(
      child: Transform.translate(
        offset: Offset(width * (at - 0.5), height * (BoosterPack.seam - 0.5) + 14),
        child: Opacity(
          opacity: _rip.progress > 0
              ? 1 - const Interval(0, 0.25).transform(_rip.progress)
              : _rip.cutting
              ? 1
              : 0.85 * sin(hint * pi),
          child: const Icon(
            Icons.touch_app_rounded,
            size: 34,
            color: Colors.white,
            shadows: [Shadow(color: Colors.black, blurRadius: 8)],
          ),
        ),
      ),
    );
  }

  /// The pack's cards, to tap one to see it again.
  Widget _results() {
    final cards = widget.cards;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final width = min(
          150.0,
          min(
            (constraints.maxWidth - 32 - 2 * gap) / 3,
            // Two rows of cards.
            ((constraints.maxHeight - 32 - gap) / 2) * CollectibleCard.aspectRatio,
          ),
        );
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final (i, card) in cards.indexed)
                  TweenAnimationBuilder<double>(
                    key: ValueKey(card.id),
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 300 + i * 60),
                    curve: Curves.easeOutBack,
                    builder: (context, value, child) => Transform.scale(scale: value, child: child),
                    child: GestureDetector(
                      onTap: () => _inspect(card),
                      child: SizedBox(
                        width: width,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            CollectibleCardTile(
                              face: CardFace.ofCard(card, week: widget.weekOf(card.week)),
                            ),
                            if (widget.newCards.contains(card.id))
                              const Positioned(top: -8, right: -6, child: NewCardBadge()),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One card of the pack: its back glowing in its frame's colour flips into
/// the collectible card, which bursts in that colour, gold cards out of a
/// white flash. Shorter than a pulled hero's, since a pack comes every day.
/// Tap to see it all, then to move on; once revealed, it tilts in the light.
class _CardReveal extends StatefulWidget {
  const _CardReveal({
    super.key,
    required this.face,
    required this.glow,
    required this.rarity,
    required this.animate,
    required this.onDone,
    this.isNew = false,
    this.progress,
    this.onSkip,
  });

  final CardFace face;
  final Color glow;

  /// A card you didn't have before the pack, which says so once revealed.
  final bool isNew;

  /// How it sounds, like a pull of this rarity.
  final Rarity rarity;

  /// Whether it flips and bursts; not when shown again from the overview.
  final bool animate;
  final VoidCallback onDone;

  /// Which card of the pack this is, e.g. "3 / 5".
  final String? progress;

  /// Skips the rest of the pack.
  final VoidCallback? onSkip;

  @override
  State<_CardReveal> createState() => _CardRevealState();
}

class _CardRevealState extends State<_CardReveal> with TickerProviderStateMixin {
  late final _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));
  late final _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  /// The reveal's fanfare, once.
  bool _revealHeard = false;

  @override
  void initState() {
    super.initState();
    _flip.addStatusListener((status) {
      if (status == AnimationStatus.completed && _burst.isDismissed) {
        _revealSound();
        _burst.forward();
      }
    });
    if (widget.animate) {
      sound.cardFlips();
      _flip.forward();
    } else {
      _flip.value = 1;
      _burst.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) _showAll();
  }

  void _revealSound() {
    if (_revealHeard || !widget.animate) return;
    _revealHeard = true;
    sound.cardRevealed(widget.rarity);
  }

  void _showAll() {
    // Skipping still ends on the card's fanfare.
    _revealSound();
    _flip.value = 1;
    _burst.value = 1;
  }

  void _tap() => _burst.isCompleted ? widget.onDone() : _showAll();

  /// From the keyboard: what a tap does.
  void advance() => _tap();

  @override
  void dispose() {
    _flip.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: AnimatedBuilder(
        animation: Listenable.merge([_flip, _burst]),
        builder: (context, _) {
          final burst = _burst.value;
          final angle = Curves.easeInOut.transform(_flip.value) * pi;
          final showFront = angle > pi / 2;
          // Gold cards burst out of a white flash.
          final flash = widget.face.frame == CardFrame.gold && burst > 0 && widget.animate
              ? 0.9 * (1 - const Interval(0, 0.35).transform(burst))
              : 0.0;
          final pop = 1 + 0.06 * sin(pi * const Interval(0, 0.5).transform(burst));
          return Stack(
            children: [
              // Opaque, so the fan underneath doesn't show through.
              const Positioned.fill(child: ColoredBox(color: Colors.black)),
              Positioned.fill(
                child: CustomPaint(
                  painter: RevealGlow(
                    color: widget.glow,
                    intensity: 0.4 + 0.4 * burst,
                    burst: widget.animate
                        ? Curves.easeOut.transform(const Interval(0, 0.7).transform(burst))
                        : 0,
                    sparkle: widget.face.frame != CardFrame.common,
                  ),
                ),
              ),
              Positioned.fill(
                top: 48,
                bottom: 56,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Room below for the chip of a new card.
                    final chip = widget.isNew ? 52.0 : 0.0;
                    final width = min(
                      300.0,
                      min(
                        constraints.maxWidth * 0.78,
                        (constraints.maxHeight - chip) * CollectibleCard.aspectRatio,
                      ),
                    );
                    final card = Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0012)
                        ..rotateY(showFront ? angle - pi : angle)
                        ..scaleByDouble(pop, pop, 1, 1),
                      child: SizedBox(
                        width: width,
                        child: showFront
                            ? TiltingCard(
                                frame: widget.face.frame,
                                child: CollectibleCard(face: widget.face),
                              )
                            : CollectibleCardBack(glow: widget.glow),
                      ),
                    );
                    if (!widget.isNew) return Center(child: card);
                    final frame = widget.face.frame;
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          card,
                          const SizedBox(height: 12),
                          Opacity(
                            opacity: const Interval(0.5, 0.9).transform(burst),
                            child: Chip(
                              backgroundColor: frame.gem,
                              side: BorderSide.none,
                              avatar: Icon(Icons.fiber_new_rounded, color: frame.ink),
                              label: Text(
                                'New card!',
                                style: TextStyle(color: frame.ink, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (flash > 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(color: Colors.white.withValues(alpha: flash)),
                  ),
                ),
              Positioned(
                top: 0,
                left: 16,
                right: 8,
                height: 48,
                child: Row(
                  children: [
                    Text(
                      widget.progress ?? '',
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    if (widget.onSkip != null)
                      TextButton(
                        onPressed: widget.onSkip,
                        child: const Text('Skip', style: TextStyle(color: Colors.white)),
                      ),
                  ],
                ),
              ),
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Opacity(
                  opacity: _burst.isCompleted ? 1 : 0.4,
                  child: Text(
                    _burst.isCompleted ? 'Tap to continue' : 'Tap to skip',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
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

/// A "NEW" tag on a card you didn't have before the pack.
class NewCardBadge extends StatelessWidget {
  const NewCardBadge({super.key});

  @override
  Widget build(BuildContext context) {
    // Red like the app's other badges.
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.error,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 4)],
      ),
      child: Text(
        'NEW',
        style: TextStyle(
          color: colors.onError,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
