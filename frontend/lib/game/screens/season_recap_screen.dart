import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/season_recap.dart';
import '../rules/seasons.dart';
import '../rules/themes.dart';
import '../sound.dart';
import '../widgets/card_art.dart';
import '../widgets/game_action.dart';
import '../widgets/sketch_canvas.dart';
import 'ranking_detail_screen.dart';

/// A finished season's recap ([SeasonRecap]), told like a "wrapped": your
/// own season as a story of animated pages (tap the right of the screen, →
/// or Space to go on, the left or ← to go back), then an overview with all of
/// it and every player's season totals. The story ends on what the next
/// season brings and a thank-you: closing the recap the first time earns
/// [Seasons.recapPulls] pulls. Opens on the latest finished season by default
/// (the season highlights open the others). It has its own music, and sound
/// effects on every page.
class SeasonRecapScreen extends StatefulWidget {
  const SeasonRecapScreen({super.key, required this.controller, this.season, this.preview = false});

  final GameSession controller;

  /// The season to open; the latest finished one by default.
  final int? season;

  /// A server admin's preview ([GameSession.canManageServers]): the season
  /// going on too, with its numbers so far, marked as a preview. It never
  /// counts as seeing the recap, so it earns no pulls.
  final bool preview;

  @override
  State<SeasonRecapScreen> createState() => _SeasonRecapScreenState();
}

class _SeasonRecapScreenState extends State<SeasonRecapScreen> {
  late final int _season = widget.season ?? widget.controller.recapSeasons.last;
  SeasonRecap? _recap;
  bool _loading = true;

  /// Whether this is the first time you see this recap: closing it earns its
  /// pulls ([GameSession.seenRecap]).
  late final bool _firstTime = !widget.preview && widget.controller.unseenRecaps.contains(_season);

  /// The page of the story shown; [_StoryPage.values.length] - 1 is the
  /// overview.
  int _page = 0;

  @override
  void initState() {
    super.initState();
    sound.playMusic(GameSound.recapMusicFile);
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    sound.playMusic(GameSound.musicFile);
    // The thank-you pulls, once you've seen it: they fly into the pulls chip
    // of the screen below. If it fails, the recap just stays unseen, and they
    // wait for the next time.
    // Once the tree is built again: the session tells the screens below.
    if (_firstTime && _recap != null) {
      final controller = widget.controller;
      final season = _season;
      unawaited(Future.microtask(() => controller.seenRecap(season)).catchError((Object _) {}));
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final season = _season;
    final recap = await runGameQuery(
      context,
      () => widget.controller.seasonRecap(season, preview: widget.preview),
    );
    if (!mounted) return;
    setState(() {
      _recap = recap ?? _recap;
      _loading = false;
    });
  }

  static final _last = _StoryPage.values.length - 1;

  void _go(int by) => _turn((_page + by).clamp(0, _last));

  /// Turns to [page] with a whoosh, and a chime for the overview.
  void _turn(int page) {
    if (page == _page) return;
    sound.swing();
    if (page == _last) sound.unlock();
    setState(() => _page = page);
  }

  @override
  Widget build(BuildContext context) {
    final screen = _screen(context);
    if (!widget.preview) return screen;
    return Banner(message: 'PREVIEW', location: BannerLocation.topStart, child: screen);
  }

  Widget _screen(BuildContext context) {
    final recap = _recap;
    if (recap == null || recap.season != _season) {
      return Scaffold(
        backgroundColor: _Story.night,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          title: Text('Season $_season recap'),
        ),
        body: Center(
          child: _loading
              ? const CircularProgressIndicator(color: Colors.white)
              : const Text("The recap couldn't be loaded.", style: TextStyle(color: Colors.white)),
        ),
      );
    }
    if (_page == _last) {
      return _Overview(controller: widget.controller, recap: recap, onReplay: () => _turn(0));
    }
    return _Story(
      recap: recap,
      page: _StoryPage.values[_page],
      onNext: () => _go(1),
      onBack: () => _go(-1),
      onSkip: () => _turn(_last),
    );
  }
}

/// The pages of the story, the overview last.
enum _StoryPage {
  intro,
  drawings,
  boosts,
  fan,
  favourite,
  top,
  bestWin,
  nemesis,
  hurrier,
  nextSeason,
  thanks,
  overview,
}

/// Plays [cues] (a sound each, after its delay in milliseconds) once it
/// shows, and none left once it's gone.
class _Cues extends StatefulWidget {
  const _Cues({super.key, required this.cues, required this.child});

  final List<(int, VoidCallback)> cues;
  final Widget child;

  @override
  State<_Cues> createState() => _CuesState();
}

class _CuesState extends State<_Cues> {
  final _timers = <Timer>[];

  @override
  void initState() {
    super.initState();
    for (final (delay, play) in widget.cues) {
      _timers.add(Timer(Duration(milliseconds: delay), play));
    }
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A story page: a dark, colourful background with floating sparkles,
/// progress bars on top, and its content animating in.
class _Story extends StatelessWidget {
  const _Story({
    required this.recap,
    required this.page,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
  });

  final SeasonRecap recap;
  final _StoryPage page;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onSkip;

  static const night = Color(0xFF120A2A);

  /// Each page's two background colours.
  static const _colors = {
    _StoryPage.intro: (Color(0xFF6A11CB), Color(0xFF2575FC)),
    _StoryPage.drawings: (Color(0xFFFF512F), Color(0xFFDD2476)),
    _StoryPage.boosts: (Color(0xFFF7971E), Color(0xFFFF5E62)),
    _StoryPage.fan: (Color(0xFFEC008C), Color(0xFF7B2FF7)),
    _StoryPage.favourite: (Color(0xFF4568DC), Color(0xFFB06AB3)),
    _StoryPage.top: (Color(0xFF11998E), Color(0xFF2B5876)),
    _StoryPage.bestWin: (Color(0xFFDAA520), Color(0xFF8E2DE2)),
    _StoryPage.nemesis: (Color(0xFF8E0E00), Color(0xFF1F1C18)),
    _StoryPage.hurrier: (Color(0xFFE53935), Color(0xFFFF8A3D)),
    _StoryPage.nextSeason: (Color(0xFF0F2027), Color(0xFF2C5364)),
    _StoryPage.thanks: (Color(0xFFFF6A88), Color(0xFFFFB86C)),
  };

  @override
  Widget build(BuildContext context) {
    final (from, to) = _colors[page]!;
    final count = _StoryPage.values.length - 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): onNext,
        const SingleActivator(LogicalKeyboardKey.space): onNext,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): onBack,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: night,
          body: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final width = MediaQuery.sizeOf(context).width;
              details.globalPosition.dx < width / 3 ? onBack() : onNext();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [from, to, night],
                  stops: const [0, 0.6, 1],
                ),
              ),
              child: Stack(
                children: [
                  Positioned.fill(child: _Sparkles(seed: page.index)),
                  SafeArea(
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
                          child: Row(
                            children: [
                              for (var i = 0; i < count; i++)
                                Expanded(
                                  child: Container(
                                    height: 4,
                                    margin: const EdgeInsets.symmetric(horizontal: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: i <= page.index ? 0.95 : 0.3,
                                      ),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              TextButton(
                                onPressed: onSkip,
                                style: TextButton.styleFrom(foregroundColor: Colors.white),
                                child: const Text('Skip'),
                              ),
                              IconButton(
                                tooltip: 'Close',
                                color: Colors.white,
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () => Navigator.of(context).maybePop(),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 450),
                            transitionBuilder: (child, animation) => FadeTransition(
                              opacity: animation,
                              child: ScaleTransition(
                                scale: Tween(begin: 0.92, end: 1.0).animate(animation),
                                child: child,
                              ),
                            ),
                            child: _Cues(
                              key: ValueKey(page),
                              cues: _cues(),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 520),
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: page == _StoryPage.drawings
                                        ? _pageContent()
                                        // Shrunk to fit a small screen.
                                        : LayoutBuilder(
                                            builder: (context, constraints) => FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: SizedBox(
                                                width: constraints.maxWidth,
                                                child: _pageContent(),
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            page == _StoryPage.thanks
                                ? 'Tap for your season at a glance'
                                : 'Tap to continue',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.7)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The page's sound effects, each with its delay in milliseconds, in step
  /// with its animations (the drawings' pops come from [_DrawingsReveal]).
  List<(int, VoidCallback)> _cues() {
    final you = recap.you;
    return switch (page) {
      _StoryPage.intro => [(250, sound.starDrop)],
      _StoryPage.drawings => [if (you.drawings.isNotEmpty) (2450, sound.reward)],
      _StoryPage.boosts => [
        if (you.boostStars > 0) ...[(150, sound.starDrop), (1750, sound.reward)],
      ],
      _StoryPage.fan => [if (you.fan != null) (300, sound.unlock)],
      _StoryPage.favourite => [
        if (you.favourite != null) ...[
          (150, sound.starDrop),
          (400, sound.starDrop),
          (700, sound.unlock),
        ],
      ],
      // A card flipping over for each place, as it rises.
      _StoryPage.top => [
        for (final (i, _) in you.top.indexed) (300 + (2 - i) * 350, sound.cardFlips),
      ],
      _StoryPage.bestWin => [
        if (you.bestWin != null) ...[
          (400, () => sound.blow(hard: true)),
          (800, () => sound.fightResult(won: true)),
        ],
      ],
      _StoryPage.nemesis => [
        if (you.nemesis == null)
          (400, () => sound.fightResult(won: true))
        else ...[
          (400, sound.knockout),
          (800, () => sound.fightResult(won: false)),
        ],
      ],
      _StoryPage.hurrier => [
        if (you.hurrier case final hurrier?) ...[
          (200, sound.timeUp),
          for (final (i, _) in hurrier.messages.indexed) (900 + i * 450, sound.swing),
        ],
      ],
      _StoryPage.nextSeason => [
        (300, sound.starDrop),
        for (var i = 0; i < _NextSeasonPage.themesOf(recap.season + 1).length; i++)
          (700 + i * 150, sound.recapPop),
      ],
      _StoryPage.thanks => [(400, sound.starDrop), (900, sound.reward)],
      _StoryPage.overview => [],
    };
  }

  Widget _pageContent() {
    final you = recap.you;
    return switch (page) {
      _StoryPage.intro => _IntroPage(season: recap.season),
      _StoryPage.drawings => _DrawingsPage(season: recap.season, drawings: you.drawings),
      _StoryPage.boosts => _BoostsPage(stars: you.boostStars, drawings: you.drawings.length),
      _StoryPage.fan => _FanPage(fan: you.fan, total: you.boostStars),
      _StoryPage.favourite => _FavouritePage(favourite: you.favourite, total: you.boostsGiven),
      _StoryPage.top => _TopPage(top: you.top),
      _StoryPage.bestWin => _FightPage(fight: you.bestWin, won: true),
      _StoryPage.nemesis => _FightPage(fight: you.nemesis, won: false),
      _StoryPage.hurrier => _HurrierPage(hurrier: you.hurrier),
      _StoryPage.nextSeason => _NextSeasonPage(season: recap.season + 1),
      _StoryPage.thanks => _ThanksPage(season: recap.season),
      _StoryPage.overview => const SizedBox.shrink(),
    };
  }
}

/// Sparkles floating up the background, still when animations are off.
class _Sparkles extends StatefulWidget {
  const _Sparkles({required this.seed});

  final int seed;

  @override
  State<_Sparkles> createState() => _SparklesState();
}

class _SparklesState extends State<_Sparkles> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, duration: const Duration(seconds: 12));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(child: CustomPaint(painter: _SparklePainter(_controller, widget.seed))),
  );
}

class _SparklePainter extends CustomPainter {
  _SparklePainter(this.time, int seed)
    : _dots = [
        for (final random in [Random(seed)])
          for (var i = 0; i < 36; i++)
            (
              random.nextDouble(),
              random.nextDouble(),
              1 + random.nextDouble() * 3,
              random.nextDouble(),
            ),
      ],
      super(repaint: time);

  final Animation<double> time;

  /// Each sparkle's x, starting height, size and speed.
  final List<(double, double, double, double)> _dots;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final (x, y, radius, speed) in _dots) {
      final t = (y + time.value * (0.5 + speed)) % 1;
      final dx = x * size.width + sin((t + x) * 2 * pi) * 12;
      final dy = size.height * (1 - t);
      paint.color = Colors.white.withValues(alpha: 0.15 + 0.5 * sin(t * pi));
      canvas.drawCircle(Offset(dx, dy), radius, paint);
    }
  }

  @override
  bool shouldRepaint(_SparklePainter old) => false;
}

/// [child] coming in after [delay]: rising, growing and fading in.
class _Pop extends StatelessWidget {
  const _Pop({required this.child, this.delay = 0, this.from = const Offset(0, 0.3)});

  final Widget child;

  /// When it starts, in milliseconds after the page shows.
  final int delay;

  /// Where it comes from, in its own sizes.
  final Offset from;

  @override
  Widget build(BuildContext context) {
    const length = 700;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: delay + length),
      builder: (context, value, child) {
        final t = Curves.easeOutBack.transform(
          ((value * (delay + length) - delay) / length).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: FractionalTranslation(
            translation: from * (1 - t),
            child: Transform.scale(scale: 0.6 + 0.4 * t, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// A number counting up to [value].
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.style, this.prefix = '', this.suffix = ''});

  final int value;
  final TextStyle? style;
  final String prefix;
  final String suffix;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: value.toDouble()),
    duration: const Duration(milliseconds: 1600),
    curve: Curves.easeOutCubic,
    builder: (context, n, _) => Text('$prefix${n.round()}$suffix', style: style),
  );
}

/// The big headline, the small line under it.
class _Headline extends StatelessWidget {
  const _Headline(this.text, {this.delay = 0});

  final String text;
  final int delay;

  @override
  Widget build(BuildContext context) => _Pop(
    delay: delay,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
        color: Colors.white,
        fontWeight: FontWeight.w800,
        shadows: _textShadows,
      ),
    ),
  );
}

class _Caption extends StatelessWidget {
  const _Caption(this.text, {this.delay = 0});

  final String text;
  final int delay;

  @override
  Widget build(BuildContext context) => _Pop(
    delay: delay,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: Colors.white.withValues(alpha: 0.9),
        shadows: _textShadows,
      ),
    ),
  );
}

/// A soft dark glow, so white text reads over the cards too.
final _textShadows = [Shadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 12)];

TextStyle? _bigNumber(BuildContext context, {Color color = Colors.white}) =>
    Theme.of(context).textTheme.displayLarge?.copyWith(
      color: color,
      fontWeight: FontWeight.w900,
      shadows: [Shadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 16)],
    );

/// A drawing as a cardboard card, glowing in [glow].
class _Card extends StatelessWidget {
  const _Card({required this.card, required this.width, this.glow});

  final CharacterCard card;
  final double width;
  final Color? glow;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    decoration: glow == null
        ? null
        : BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: [BoxShadow(color: glow!, blurRadius: 28, spreadRadius: 2)],
          ),
    child: CardboardCard(child: SketchView(card.sketch)),
  );
}

class _IntroPage extends StatelessWidget {
  const _IntroPage({required this.season});

  final int season;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const _Pop(child: Icon(Icons.auto_awesome_rounded, size: 96, color: AppPalette.rarityLegend)),
      const SizedBox(height: 16),
      _Pop(
        delay: 250,
        child: Text(
          'Season $season',
          style: _bigNumber(context)?.copyWith(fontSize: 64),
          textAlign: TextAlign.center,
        ),
      ),
      const _Headline('Wrapped', delay: 450),
      const SizedBox(height: 24),
      const _Caption(
        'Your drawings, your fans, your rivals: here\'s how your season went.',
        delay: 800,
      ),
    ],
  );
}

/// Your drawings: how many, all of them flying in together.
class _DrawingsPage extends StatelessWidget {
  const _DrawingsPage({required this.season, required this.drawings});

  final int season;
  final List<CharacterCard> drawings;

  @override
  Widget build(BuildContext context) {
    if (drawings.isEmpty) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _Pop(child: Icon(Icons.brush_rounded, size: 80, color: Colors.white)),
          _Headline('No challengers in season $season', delay: 200),
          const SizedBox(height: 12),
          const _Caption('A blank canvas: next season is all yours.', delay: 400),
        ],
      );
    }
    // Laid out from the bottom up, so the cards are painted first: close up,
    // they run under the headline rather than over it.
    return Column(
      mainAxisSize: MainAxisSize.min,
      verticalDirection: VerticalDirection.up,
      children: [
        Flexible(child: _DrawingsReveal(drawings: drawings)),
        const SizedBox(height: 20),
        _Headline(drawings.length == 1 ? 'challenger' : 'challengers', delay: 300),
        _Pop(
          delay: 150,
          child: _CountUp(value: drawings.length, style: _bigNumber(context)),
        ),
        const _Caption('This season you drew'),
      ],
    );
  }
}

/// All your drawings as a grid of cards, seen through a camera: it starts
/// close on the first as it pops up, then zooms out while the others pop up
/// one after another, until all of them show.
class _DrawingsReveal extends StatefulWidget {
  const _DrawingsReveal({required this.drawings});

  final List<CharacterCard> drawings;

  @override
  State<_DrawingsReveal> createState() => _DrawingsRevealState();
}

class _DrawingsRevealState extends State<_DrawingsReveal> with SingleTickerProviderStateMixin {
  late final _camera = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );

  /// When the camera starts zooming out, and when the last card pops up.
  static const _zoomFrom = 0.18;
  static const _lastCard = 0.85;

  /// When card [i] of [count] pops up, as a share of the animation.
  static double _appearsAt(int i, int count) =>
      i == 0 ? 0.0 : _zoomFrom + (_lastCard - _zoomFrom) * i / count;

  /// The cards popped up so far, and when the last pop sounded: one at a
  /// time, at most every 60 ms, so a big mosaic patters rather than roars.
  var _popped = 0;
  var _poppedAt = -1.0;

  @override
  void initState() {
    super.initState();
    _camera.addListener(_pop);
  }

  void _pop() {
    final t = _camera.value;
    final count = widget.drawings.length;
    var shown = _popped;
    while (shown < count && _appearsAt(shown, count) <= t) {
      shown++;
    }
    if (shown == _popped) return;
    _popped = shown;
    if (t - _poppedAt < 60 / _camera.duration!.inMilliseconds) return;
    _poppedAt = t;
    sound.recapPop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_camera.isDismissed) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _camera.value = 1;
      } else {
        _camera.forward();
      }
    }
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drawings = widget.drawings;
    final count = drawings.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0;
        final height = constraints.maxHeight.isFinite ? constraints.maxHeight : 400.0;
        // The biggest cards that fit them all.
        var card = 80.0;
        var columns = 1;
        while (true) {
          columns = max(1, ((width + gap) / (card + gap)).floor());
          final rows = (count / columns).ceil();
          if (card <= 16 || rows * (card / cardAspectRatio + gap) - gap <= height) break;
          card -= 2;
        }
        final cardHeight = card / cardAspectRatio;
        final rows = (count / columns).ceil();
        final gridWidth = min(count, columns) * (card + gap) - gap;
        final gridHeight = rows * (cardHeight + gap) - gap;
        final first = Offset(card / 2, cardHeight / 2);
        final center = Offset(gridWidth / 2, gridHeight / 2);
        // Close enough on the first that it fills most of the view.
        final close = max(1.0, min(gridWidth * 0.7 / card, gridHeight * 0.7 / cardHeight));
        final random = Random(count);
        final tilts = [for (var i = 0; i < count; i++) (random.nextDouble() - 0.5) * 0.25];
        // Not clipped: close up, the cards run off to the screen's edges.
        return SizedBox(
          width: gridWidth,
          height: gridHeight,
          child: AnimatedBuilder(
            animation: _camera,
            builder: (context, _) {
              final t = _camera.value;
              final zoom = Curves.easeInOutCubic.transform(
                ((t - _zoomFrom) / (1 - _zoomFrom)).clamp(0.0, 1.0),
              );
              // The cards are laid out as big as close up, so they stay
              // sharp there, and shrink as the camera zooms out.
              final scale = (close + (1 - close) * zoom) / close;
              final focus = Offset.lerp(first, center, zoom)! * close;
              final camera = Matrix4.translationValues(center.dx, center.dy, 0)
                  .multiplied(Matrix4.diagonal3Values(scale, scale, 1))
                  .multiplied(Matrix4.translationValues(-focus.dx, -focus.dy, 0));
              return Transform(
                transform: camera,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    for (final (i, drawing) in drawings.indexed)
                      Positioned(
                        left: (i % columns) * (card + gap) * close,
                        top: (i ~/ columns) * (cardHeight + gap) * close,
                        width: card * close,
                        child: Builder(
                          builder: (context) {
                            final appears = _appearsAt(i, count);
                            final pop = ((t - appears) / 0.08).clamp(0.0, 1.0);
                            return Opacity(
                              opacity: pop,
                              child: Transform.scale(
                                scale: 0.4 + 0.6 * Curves.easeOutBack.transform(pop),
                                child: Transform.rotate(
                                  angle: tilts[i],
                                  child: _Card(card: drawing, width: card * close),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// The boost stars your challengers got, bursting out.
class _BoostsPage extends StatelessWidget {
  const _BoostsPage({required this.stars, required this.drawings});

  final int stars;
  final int drawings;

  @override
  Widget build(BuildContext context) {
    if (stars == 0) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.star_outline_rounded, size: 96, color: Colors.white)),
          _Headline('No boosts this season', delay: 200),
          SizedBox(height: 12),
          _Caption('Draw a few challengers next season: the stars will follow.', delay: 400),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Caption('Your challengers got'),
        const SizedBox(height: 12),
        SizedBox(
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < 12; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 1400 + i * 40),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset.fromDirection(i * pi / 6, 90 * t),
                    child: Opacity(opacity: (1 - t * 0.6).clamp(0.0, 1.0), child: child),
                  ),
                  child: const Icon(Icons.star_rounded, color: AppPalette.star, size: 26),
                ),
              _Pop(
                child: _CountUp(
                  value: stars,
                  prefix: '+',
                  suffix: ' ★',
                  style: _bigNumber(context, color: AppPalette.star),
                ),
              ),
            ],
          ),
        ),
        const _Headline('boost stars', delay: 300),
        const SizedBox(height: 12),
        if (drawings > 0)
          _Caption('That\'s ${(stars / drawings).toStringAsFixed(1)} ★ a challenger.', delay: 700),
      ],
    );
  }
}

/// The player who boosted you most, hearts floating up.
class _FanPage extends StatelessWidget {
  const _FanPage({required this.fan, required this.total});

  final RecapPlayerTotal? fan;
  final int total;

  @override
  Widget build(BuildContext context) {
    final fan = this.fan;
    if (fan == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.favorite_border_rounded, size: 96, color: Colors.white)),
          _Headline('No biggest fan yet', delay: 200),
          SizedBox(height: 12),
          _Caption('Your fans are waiting for your next challenger.', delay: 400),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Caption('Your biggest fan'),
        const SizedBox(height: 12),
        SizedBox(
          height: 160,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < 8; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 1200 + i * 180),
                  curve: Curves.easeOut,
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset((i - 3.5) * 22 + sin(t * 2 * pi + i) * 8, 40 - 130 * t),
                    child: Opacity(opacity: (1 - t).clamp(0.0, 1.0), child: child),
                  ),
                  child: const Icon(Icons.favorite_rounded, color: Color(0xFFFF4D8D), size: 22),
                ),
              _Pop(
                child: Text(
                  fan.player.name,
                  textAlign: TextAlign.center,
                  style: _bigNumber(context)?.copyWith(fontSize: 52),
                ),
              ),
            ],
          ),
        ),
        _Headline('gave your challengers ${fan.value}\u00a0★', delay: 300),
        const SizedBox(height: 12),
        if (total > 0)
          _Caption('${(100 * fan.value / total).round()}% of all your boost stars.', delay: 600),
      ],
    );
  }
}

/// The player whose challengers you boosted most, stars flying into their
/// name.
class _FavouritePage extends StatelessWidget {
  const _FavouritePage({required this.favourite, required this.total});

  final RecapPlayerTotal? favourite;
  final int total;

  @override
  Widget build(BuildContext context) {
    final favourite = this.favourite;
    if (favourite == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.volunteer_activism_outlined, size: 96, color: Colors.white)),
          _Headline("You didn't boost anyone this season", delay: 200),
          SizedBox(height: 12),
          _Caption('Your stars are waiting for their favourite.', delay: 400),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Caption('The player you boosted most'),
        const SizedBox(height: 12),
        SizedBox(
          height: 180,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < 10; i++)
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: Duration(milliseconds: 900 + i * 90),
                  curve: Curves.easeInCubic,
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset.fromDirection(i * pi / 5 + t * 1.5, 130 * (1 - t)),
                    child: Opacity(opacity: sin(t * pi).clamp(0.0, 1.0), child: child),
                  ),
                  child: const Icon(Icons.star_rounded, color: AppPalette.star, size: 24),
                ),
              _Pop(
                delay: 700,
                child: Text(
                  favourite.player.name,
                  textAlign: TextAlign.center,
                  style: _bigNumber(context)?.copyWith(fontSize: 52),
                ),
              ),
            ],
          ),
        ),
        _Headline('got ${favourite.value}\u00a0★ from you', delay: 900),
        const SizedBox(height: 12),
        if (total > 0)
          _Caption(
            '${(100 * favourite.value / total).round()}% of the $total\u00a0★ you gave.',
            delay: 1100,
          ),
      ],
    );
  }
}

/// Your three most boosted challengers, on a podium, each with its share of
/// the most it could have got.
class _TopPage extends StatelessWidget {
  const _TopPage({required this.top});

  final List<RecapBoosted> top;

  @override
  Widget build(BuildContext context) {
    if (top.isEmpty) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.emoji_events_outlined, size: 96, color: Colors.white)),
          _Headline('No podium this season', delay: 200),
        ],
      );
    }
    // 2nd, 1st, 3rd.
    final order = [if (top.length > 1) 1, 0, if (top.length > 2) 2];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Headline('Your most boosted'),
        const _Caption('of the most boost stars they could have got', delay: 150),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final i in order)
              Expanded(
                child: _Pop(
                  delay: 300 + (2 - i) * 350,
                  from: const Offset(0, 1),
                  child: _Podium(place: i + 1, boosted: top[i]),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Podium extends StatelessWidget {
  const _Podium({required this.place, required this.boosted});

  final int place;
  final RecapBoosted boosted;

  static const _medals = [AppPalette.rarityLegend, Color(0xFFC0C7D0), Color(0xFFCD7F32)];

  @override
  Widget build(BuildContext context) {
    final medal = _medals[place - 1];
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: boosted.share),
              duration: const Duration(milliseconds: 1800),
              curve: Curves.easeOutCubic,
              builder: (context, share, _) => Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: share,
                      strokeWidth: 7,
                      color: medal,
                      backgroundColor: Colors.white24,
                    ),
                  ),
                  Text(
                    '${(share * 100).round()}%',
                    style: textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _Card(
            card: boosted.card,
            width: place == 1 ? 96 : 76,
            glow: medal.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 6),
          Text(
            boosted.card.subject,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelLarge?.copyWith(color: Colors.white),
          ),
          Text(
            '${boosted.stars} of ${boosted.possible} ★',
            style: textTheme.labelMedium?.copyWith(color: Colors.white70),
          ),
          const SizedBox(height: 6),
          Container(
            height: 24.0 + (4 - place) * 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: medal,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Text(
              '$place',
              style: textTheme.titleLarge?.copyWith(
                color: AppPalette.ink,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The strongest challenger you defeated ([won]), or that defeated you: it
/// slams in against your stars.
class _FightPage extends StatelessWidget {
  const _FightPage({required this.fight, required this.won});

  final RecapFight? fight;
  final bool won;

  @override
  Widget build(BuildContext context) {
    final fight = this.fight;
    if (fight == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(
            child: Icon(
              won ? Icons.sports_mma_rounded : Icons.shield_rounded,
              size: 96,
              color: Colors.white,
            ),
          ),
          _Headline(won ? 'No wins this season' : 'Undefeated!', delay: 200),
          const SizedBox(height: 12),
          _Caption(
            won
                ? 'Your heroes are warming up for next season.'
                : 'No challenger beat the fighters you sent.',
            delay: 400,
          ),
        ],
      );
    }
    final glow = won ? AppPalette.rarityLegend : const Color(0xFFFF1744);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Caption(won ? 'The strongest challenger you defeated' : 'Your nemesis'),
        const SizedBox(height: 16),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          builder: (context, t, child) {
            final slam = Curves.elasticOut.transform(t);
            // The nemesis shakes as it lands.
            final shake = won ? 0.0 : sin(t * pi * 10) * 10 * (1 - t);
            return Transform.translate(
              offset: Offset(shake, 0),
              child: Transform.scale(
                scale: 2 - slam,
                child: Opacity(opacity: t, child: child),
              ),
            );
          },
          child: _Card(card: fight.card, width: 160, glow: glow),
        ),
        const SizedBox(height: 12),
        _Pop(
          delay: 400,
          child: Text(
            fight.card.subject,
            style: textTheme.headlineMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        _Caption('"${fight.card.title}" by ${fight.card.artist}', delay: 500),
        const SizedBox(height: 16),
        _Pop(
          delay: 800,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Stars(
                label: 'Yours',
                stars: fight.yourStars,
                extra: fight.yourExtraStars,
                win: won,
                gaveUp: fight.surrendered,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'VS',
                  style: textTheme.headlineSmall?.copyWith(
                    color: glow,
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              _Stars(label: 'Theirs', stars: fight.stars, extra: fight.extraStars, win: !won),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _Caption('on day ${fight.day}', delay: 1000),
      ],
    );
  }
}

/// A side's stars in a fight, as the fight counted them, and how many of
/// them were win rate [extra] stars; "You gave up" for a fight you gave up.
class _Stars extends StatelessWidget {
  const _Stars({
    required this.label,
    required this.stars,
    required this.win,
    this.extra = 0,
    this.gaveUp = false,
  });

  final String label;
  final int stars;
  final int extra;
  final bool win;
  final bool gaveUp;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.headlineMedium?.copyWith(
      color: win ? AppPalette.star : Colors.white,
      fontWeight: FontWeight.w900,
    );
    return Column(
      children: [
        Text(label, style: textTheme.labelLarge?.copyWith(color: Colors.white70)),
        if (gaveUp)
          // Over two lines if it must, beside the challenger's stars.
          SizedBox(
            width: 110,
            child: Text(
              'You gave up',
              textAlign: TextAlign.center,
              style: style?.copyWith(fontSize: textTheme.titleLarge?.fontSize),
            ),
          )
        else
          _CountUp(value: stars, suffix: ' ★', style: style),
        if (!gaveUp && extra > 0)
          SizedBox(
            width: 110,
            child: Text(
              '${stars - extra} + $extra from win rates',
              textAlign: TextAlign.center,
              style: textTheme.labelMedium?.copyWith(color: Colors.white70),
            ),
          ),
      ],
    );
  }
}

/// A fight's stars in a line: yours vs theirs, with how many were win rate
/// extra stars, or that you gave it up.
String _fightLine(RecapFight fight) {
  String side(int stars, int extra) =>
      extra > 0 ? '$stars ★ (${stars - extra} + $extra from win rates)' : '$stars ★';
  final yours = fight.surrendered ? 'You gave up' : side(fight.yourStars, fight.yourExtraStars);
  return '$yours vs ${side(fight.stars, fight.extraStars)}';
}

/// The player who hurried you most, their messages popping up.
class _HurrierPage extends StatelessWidget {
  const _HurrierPage({required this.hurrier});

  final RecapPlayerTotal? hurrier;

  @override
  Widget build(BuildContext context) {
    final hurrier = this.hurrier;
    if (hurrier == null) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.self_improvement_rounded, size: 96, color: Colors.white)),
          _Headline('Nobody hurried you', delay: 200),
          SizedBox(height: 12),
          _Caption('A whole season of drawing in peace.', delay: 400),
        ],
      );
    }
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Caption('Always in a rush'),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1400),
          builder: (context, t, child) =>
              Transform.rotate(angle: sin(t * pi * 12) * 0.25 * (1 - t), child: child),
          child: const Icon(Icons.alarm_rounded, size: 72, color: Colors.white),
        ),
        _Pop(
          delay: 200,
          child: Text(
            hurrier.player.name,
            textAlign: TextAlign.center,
            style: _bigNumber(context)?.copyWith(fontSize: 52),
          ),
        ),
        _Headline(
          'hurried you ${hurrier.value} ${hurrier.value == 1 ? 'time' : 'times'}',
          delay: 400,
        ),
        const SizedBox(height: 16),
        for (final (i, message) in hurrier.messages.indexed)
          Align(
            alignment: i.isEven ? Alignment.centerLeft : Alignment.centerRight,
            child: _Pop(
              delay: 900 + i * 450,
              from: Offset(i.isEven ? -0.5 : 0.5, 0.4),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.only(
                    topLeft: const Radius.circular(16),
                    topRight: const Radius.circular(16),
                    bottomLeft: Radius.circular(i.isEven ? 4 : 16),
                    bottomRight: Radius.circular(i.isEven ? 16 : 4),
                  ),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8)],
                ),
                child: Text(message, style: textTheme.bodyLarge?.copyWith(color: AppPalette.ink)),
              ),
            ),
          ),
      ],
    );
  }
}

/// More to come: the next season's daily themes, Monday to Sunday, each a
/// little landscape in its colours popping in; or a promise of new worlds
/// if they aren't out yet.
class _NextSeasonPage extends StatelessWidget {
  const _NextSeasonPage({required this.season});

  final int season;

  /// [season]'s own themes, none if it has no set of its own yet.
  static List<DailyTheme> themesOf(int season) =>
      season <= DailyTheme.seasons.length ? DailyTheme.seasons[season - 1] : const [];

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Widget build(BuildContext context) {
    final themes = themesOf(season);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Caption('And there\'s more to come'),
        _Pop(
          delay: 150,
          child: Text(
            'Season $season',
            textAlign: TextAlign.center,
            style: _bigNumber(context)?.copyWith(fontSize: 56),
          ),
        ),
        _Headline(
          themes.isEmpty ? 'New worlds are on their way' : 'Seven new worlds to draw',
          delay: 300,
        ),
        const SizedBox(height: 20),
        if (themes.isEmpty)
          const _Pop(
            delay: 600,
            child: Icon(Icons.travel_explore_rounded, size: 96, color: Colors.white),
          )
        else
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (i, theme) in themes.indexed)
                _Pop(
                  delay: 700 + i * 150,
                  from: const Offset(0, 0.6),
                  child: _ThemeTile(theme: theme, weekday: _weekdays[i]),
                ),
            ],
          ),
        const SizedBox(height: 16),
        _Caption(
          themes.isEmpty
              ? 'Keep your pencils sharp.'
              : 'A new theme every day of the week, with fresh ideas to draw.',
          delay: 700 + themes.length * 150,
        ),
      ],
    );
  }
}

/// A daily theme as a little landscape: its sky, its hills, its name and
/// weekday.
class _ThemeTile extends StatelessWidget {
  const _ThemeTile({required this.theme, required this.weekday});

  final DailyTheme theme;
  final String weekday;

  @override
  Widget build(BuildContext context) {
    final ink = theme.isDark ? Colors.white : AppPalette.ink;
    return Container(
      width: 104,
      height: 92,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 10)],
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [theme.skyTop, theme.skyBottom],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _HillsPainter(theme))),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  weekday,
                  style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w800),
                ),
                Text(
                  theme.label,
                  maxLines: 2,
                  style: TextStyle(
                    color: ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A theme's three rows of hills, back to front, along the bottom.
class _HillsPainter extends CustomPainter {
  const _HillsPainter(this.theme);

  final DailyTheme theme;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, color) in theme.hills.indexed) {
      final top = size.height * (0.6 + i * 0.12);
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 4) {
        path.lineTo(x, top + sin(x / size.width * pi * (2 + i) + i * 1.7) * size.height * 0.06);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_HillsPainter old) => old.theme != theme;
}

/// Thank you for playing, and a thank-you gift: [Seasons.recapPulls] pulls,
/// yours as you close the recap the first time (`_SeasonRecapScreenState`).
class _ThanksPage extends StatelessWidget {
  const _ThanksPage({required this.season});

  final int season;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _Pop(child: Icon(Icons.favorite_rounded, size: 72, color: Colors.white)),
        _Pop(
          delay: 150,
          child: Text(
            'Thank you!',
            textAlign: TextAlign.center,
            style: _bigNumber(context)?.copyWith(fontSize: 48),
          ),
        ),
        _Headline('for playing season $season', delay: 300),
        const SizedBox(height: 12),
        _Caption(
          'We hope you keep drawing with us in season ${season + 1}, and many more.',
          delay: 500,
        ),
        const SizedBox(height: 24),
        _Pop(
          delay: 900,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(color: AppPalette.ticket.withValues(alpha: 0.6), blurRadius: 24),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.confirmation_number_rounded, size: 44, color: AppPalette.ticket),
                  const SizedBox(width: 10),
                  _CountUp(
                    value: Seasons.recapPulls,
                    prefix: '+',
                    suffix: ' pulls',
                    style: _bigNumber(context, color: AppPalette.ink)?.copyWith(fontSize: 40),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The overview: your season at a glance, then every player's season
/// totals, trophies and champions.
class _Overview extends StatelessWidget {
  const _Overview({required this.controller, required this.recap, required this.onReplay});

  final GameSession controller;
  final SeasonRecap recap;
  final VoidCallback onReplay;

  void _open(BuildContext context, CharacterCard card, String what) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RecapCardScreen(card: card, what: what),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final you = recap.you;
    final textTheme = Theme.of(context).textTheme;
    final tiles = <Widget>[
      _SummaryTile(
        icon: Icons.brush_rounded,
        color: const Color(0xFFDD2476),
        value: '${you.drawings.length}',
        label: you.drawings.length == 1 ? 'challenger drawn' : 'challengers drawn',
      ),
      _SummaryTile(
        icon: Icons.star_rounded,
        color: const Color(0xFFF7971E),
        value: '+${you.boostStars} ★',
        label: 'boost stars received',
      ),
      _SummaryTile(
        icon: Icons.favorite_rounded,
        color: const Color(0xFFEC008C),
        value: you.fan?.player.name ?? '—',
        label: you.fan == null ? 'no biggest fan' : 'biggest fan · ${you.fan!.value} ★',
      ),
      _SummaryTile(
        icon: Icons.volunteer_activism_rounded,
        color: const Color(0xFF4568DC),
        value: you.favourite?.player.name ?? '—',
        label: you.favourite == null
            ? 'you boosted nobody'
            : 'favourite · ${you.favourite!.value} ★',
      ),
      _SummaryTile(
        icon: Icons.alarm_rounded,
        color: const Color(0xFFE53935),
        value: you.hurrier?.player.name ?? '—',
        label: you.hurrier == null ? 'nobody hurried you' : 'hurried you ${you.hurrier!.value}×',
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text('Season ${recap.season} recap'),
        actions: [
          TextButton.icon(
            onPressed: onReplay,
            icon: const Icon(Icons.replay_rounded),
            label: const Text('Replay'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Your season', style: textTheme.titleLarge),
                  const SizedBox(height: 8),
                  // The challengers drawn across, the others two by two.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final height = (constraints.maxWidth - 8) / 2 / 1.6;
                      Widget tile(int i) => SizedBox(
                        height: height,
                        child: _Pop(delay: i * 120, child: tiles[i]),
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          tile(0),
                          for (var i = 1; i < tiles.length; i += 2) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: tile(i)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: i + 1 < tiles.length ? tile(i + 1) : const SizedBox(),
                                ),
                              ],
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  if (you.top.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text('Your most boosted', style: textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final (i, b) in you.top.indexed)
                          Expanded(
                            child: _CardTile(
                              card: b.card,
                              label: '#${i + 1} · ${(b.share * 100).round()}%',
                              detail: '${b.stars} of ${b.possible} ★',
                              onTap: () => _open(
                                context,
                                b.card,
                                'Your #${i + 1} most boosted: ${b.stars} of ${b.possible} ★',
                              ),
                            ),
                          ),
                        for (var i = you.top.length; i < 3; i++) const Spacer(),
                      ],
                    ),
                  ],
                  if (you.bestWin != null || you.nemesis != null) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        for (final (fight, won) in [(you.bestWin, true), (you.nemesis, false)])
                          Expanded(
                            child: fight == null
                                ? Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(
                                        won ? 'No wins this season' : 'Undefeated!',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  )
                                : _CardTile(
                                    card: fight.card,
                                    label: won ? 'Best win' : 'Nemesis',
                                    detail: fight.surrendered
                                        ? 'Gave up vs ${fight.stars} ★'
                                        : '${fight.yourStars} ★ vs ${fight.stars} ★',
                                    onTap: () => _open(
                                      context,
                                      fight.card,
                                      '${won ? 'Your best win' : 'Your nemesis'}: '
                                      '${_fightLine(fight)}, on day ${fight.day}',
                                    ),
                                  ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text('Season champions', style: textTheme.titleLarge),
                  const SizedBox(height: 8),
                  for (final stat in PlayerStatKind.values) _StatTile(recap: recap, stat: stat),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final Color color;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(colors: [color, color.withValues(alpha: 0.6)]),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: Colors.white),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelMedium?.copyWith(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardTile extends StatelessWidget {
  const _CardTile({
    required this.card,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  final CharacterCard card;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Text(label, style: textTheme.labelLarge),
              const SizedBox(height: 4),
              SizedBox(width: 90, child: CardboardCard(child: SketchView(card.sketch))),
              const SizedBox(height: 4),
              Text(
                card.subject,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleSmall,
              ),
              Text(detail, style: textTheme.bodySmall),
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

/// A drawing of the recap: big (tap it for full screen), what got it there,
/// who drew it, when, its theme and who wrote its prompt.
class RecapCardScreen extends StatelessWidget {
  const RecapCardScreen({super.key, required this.card, required this.what});

  final CharacterCard card;

  /// What got it in the recap: "Your best win: …", "Drawn by you"…
  final String what;

  @override
  Widget build(BuildContext context) {
    final c = card;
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
                    what,
                    style: textTheme.titleMedium?.copyWith(color: c.rarity.color),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  DetailLine(icon: Icons.brush_rounded, label: 'Drawn by', value: c.artist),
                  DetailLine(
                    icon: Icons.calendar_today_rounded,
                    label: 'Drawn on',
                    value: 'Day ${c.day}',
                  ),
                  DetailLine(icon: Icons.landscape_rounded, label: 'Theme', value: c.scenery.label),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
