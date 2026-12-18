import 'dart:math';

import 'package:flutter/material.dart';

import '../../theme/palette.dart';

/// A big menu button: an icon over a title. Greyed out without [onTap],
/// e.g. a step of the loop that doesn't start today; a check once [done].
/// Tapping one without [onTap] shows why it isn't available: [unavailable].
class HubTile extends StatelessWidget {
  const HubTile({
    super.key,
    required this.icon,
    required this.title,
    this.onTap,
    this.done = false,
    this.badge = 0,
    this.height = 136,
    this.unavailable,
  });

  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  final bool done;
  final int badge;
  final double height;

  /// Why the tile can't be tapped right now, shown when it's tapped anyway.
  final String? unavailable;

  @override
  Widget build(BuildContext context) {
    final tile = _tile(context);
    final reason = unavailable;
    if (onTap != null || reason == null) return tile;
    return Tooltip(
      message: reason,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      preferBelow: false,
      child: tile,
    );
  }

  Widget _tile(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final accent = done ? AppPalette.victory : colors.primary;
    final muted = !enabled && !done;
    return Semantics(
      button: true,
      enabled: enabled,
      label: title,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        // Opaque, so greyed out tiles don't let the scenery through. A shade
        // off the page and outlined, so tiles stand out on a plain page too
        // (the heroes menu), where a shadow hardly shows in dark mode.
        color: muted ? colors.surfaceContainerHighest : colors.surfaceContainerHigh,
        elevation: muted ? 0 : 1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: muted ? BorderSide.none : BorderSide(color: colors.outlineVariant),
        ),
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 250),
              opacity: muted ? 0.45 : 1,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Badge(
                      isLabelVisible: badge > 0,
                      label: Text('$badge'),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 400),
                        transitionBuilder: (child, animation) =>
                            RotationTransition(turns: animation, child: child),
                        child: Icon(
                          done ? Icons.check_circle_rounded : icon,
                          key: ValueKey(done),
                          size: 44,
                          color: muted ? colors.outline : accent,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The summon button: a glowing banner whose colors keep turning, with
/// sparkles drifting across and the pulls you have ready.
class SummonTile extends StatefulWidget {
  const SummonTile({super.key, required this.pulls, required this.onTap});

  final int pulls;
  final VoidCallback onTap;

  @override
  State<SummonTile> createState() => _SummonTileState();
}

class _SummonTileState extends State<SummonTile> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  )..repeat();

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.pulls > 0;
    return Semantics(
      button: true,
      label: 'Summon',
      child: AnimatedBuilder(
        animation: _shine,
        builder: (context, child) {
          // Breathes a little while pulls are waiting.
          final pulse = ready ? 1 + 0.015 * sin(_shine.value * 4 * pi) : 1.0;
          return Transform.scale(scale: pulse, child: child);
        },
        child: SummonGlow(
          animation: _shine,
          radius: 20,
          bright: ready,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: widget.onTap,
              child: SizedBox(
                height: 132,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.auto_awesome_rounded, size: 52, color: Colors.white),
                      const SizedBox(height: 4),
                      Text(
                        'Summon',
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                          shadows: const [Shadow(color: Colors.black38, blurRadius: 6)],
                        ),
                      ),
                      if (ready)
                        Container(
                          margin: const EdgeInsets.only(top: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${widget.pulls} ${widget.pulls == 1 ? 'pull' : 'pulls'} ready',
                            style: const TextStyle(
                              color: AppPalette.ticket,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The summon look, on the summon button and the pull buttons: a gradient
/// of the rarities' colors that keeps turning with [animation], a glow
/// (pulsing while [bright]) and little stars drifting up behind [child].
class SummonGlow extends StatelessWidget {
  const SummonGlow({
    super.key,
    required this.animation,
    required this.child,
    this.radius = 20,
    this.bright = true,
    this.starSize = 14,
    this.starsAtTheEdges = false,
    this.dim = false,
  });

  final Animation<double> animation;
  final Widget child;
  final double radius;
  final bool bright;
  final double starSize;

  /// Keeps the stars off the middle, clear of a short label.
  final bool starsAtTheEdges;

  /// Toned down, next to a brighter one: darker, with fainter stars and a
  /// faint glow.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: SweepGradient(
              center: Alignment.centerLeft,
              transform: GradientRotation(t * 2 * pi),
              colors: const [
                AppPalette.rarityHero,
                AppPalette.brushPink,
                AppPalette.rarityLegend,
                AppPalette.ticket,
                AppPalette.rarityHero,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: AppPalette.rarityLegend.withValues(
                  alpha: dim ? 0.1 : (bright ? 0.35 + 0.25 * sin(t * 2 * pi).abs() : 0.2),
                ),
                blurRadius: 24,
                spreadRadius: 1,
              ),
            ],
          ),
          child: child,
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            if (dim) const Positioned.fill(child: ColoredBox(color: Colors.black38)),
            Positioned.fill(
              child: Opacity(
                opacity: dim ? 0.5 : 1,
                child: _Sparkles(animation: animation, size: starSize, atTheEdges: starsAtTheEdges),
              ),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Little stars drifting up across the summon look.
class _Sparkles extends StatelessWidget {
  const _Sparkles({required this.animation, this.size = 14, this.atTheEdges = false});

  final Animation<double> animation;
  final double size;
  final bool atTheEdges;

  /// Where each star drifts up (across the width) and when (in the loop).
  static const _stars = [
    (0.08, 0.0),
    (0.22, 0.35),
    (0.4, 0.7),
    (0.62, 0.15),
    (0.78, 0.55),
    (0.92, 0.85),
  ];
  static const _edgeStars = [
    (0.05, 0.0),
    (0.14, 0.5),
    (0.21, 0.25),
    (0.76, 0.75),
    (0.84, 0.15),
    (0.92, 0.6),
  ];

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) => Stack(
            children: [
              for (final (x, phase) in atTheEdges ? _edgeStars : _stars)
                () {
                  final p = (animation.value + phase) % 1;
                  return Positioned(
                    left: x * constraints.maxWidth,
                    top: (1 - p) * constraints.maxHeight - size / 2,
                    child: Opacity(
                      opacity: sin(p * pi).clamp(0, 1),
                      child: Icon(Icons.star_rounded, size: size, color: Colors.white),
                    ),
                  );
                }(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tiles two to a row, the last one alone if they don't add up.
class HubGrid extends StatelessWidget {
  const HubGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < tiles.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(child: tiles[i]),
                const SizedBox(width: 12),
                Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox()),
              ],
            ),
          ),
      ],
    );
  }
}
