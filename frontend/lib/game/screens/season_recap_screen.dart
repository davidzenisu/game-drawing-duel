import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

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

  /// Counts the page turns that fade from one page to the next: all but the
  /// one from your drawings on to the server's, which carries them on.
  int _scene = 0;

  /// Everyone's challengers, drawn small for the server's grid.
  _SmallCards? _others;

  @override
  void initState() {
    super.initState();
    sound.playMusic(GameSound.recapMusicFile);
    // After the first frame, so errors can show in the scaffold.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _others?.dispose();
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
      if (recap != null) {
        _others?.dispose();
        _others = _SmallCards(recap);
      }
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
    final carriesOn =
        _page == _StoryPage.drawings.index &&
        page == _StoryPage.server.index &&
        _recap!.you.drawings.isNotEmpty;
    setState(() {
      _page = page;
      if (!carriesOn) _scene++;
    });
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
      others: _others!,
      page: _StoryPage.values[_page],
      scene: _scene,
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
  server,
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
  const _Cues({super.key, required this.page, required this.cues, required this.child});

  /// The page they belong to: they start over when it changes.
  final _StoryPage page;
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
    _start();
  }

  @override
  void didUpdateWidget(_Cues old) {
    super.didUpdateWidget(old);
    if (old.page == widget.page) return;
    _stop();
    _start();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _start() {
    for (final (delay, play) in widget.cues) {
      _timers.add(Timer(Duration(milliseconds: delay), play));
    }
  }

  void _stop() {
    for (final timer in _timers) {
      timer.cancel();
    }
    _timers.clear();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A story page: a dark, colourful background with floating sparkles,
/// progress bars on top, and its content animating in.
class _Story extends StatelessWidget {
  const _Story({
    required this.recap,
    required this.others,
    required this.page,
    required this.scene,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
  });

  final SeasonRecap recap;
  final _SmallCards others;
  final _StoryPage page;

  /// Pages of the same scene follow each other without a fade.
  final int scene;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onSkip;

  static const night = Color(0xFF120A2A);

  /// Each page's two background colours.
  static const _colors = {
    _StoryPage.intro: (Color(0xFF6A11CB), Color(0xFF2575FC)),
    _StoryPage.drawings: (Color(0xFFFF512F), Color(0xFFDD2476)),
    _StoryPage.server: (Color(0xFFDD2476), Color(0xFF6A11CB)),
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
                              key: ValueKey(scene),
                              page: page,
                              cues: _cues(),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 520),
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: page == _StoryPage.drawings || page == _StoryPage.server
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
  /// with its animations (the drawings' pops come from [_DrawingsReveal] and
  /// [_ServerReveal]).
  List<(int, VoidCallback)> _cues() {
    final you = recap.you;
    return switch (page) {
      _StoryPage.intro => [(250, sound.starDrop)],
      _StoryPage.drawings => [if (you.drawings.isNotEmpty) (2450, sound.reward)],
      // Its chime comes from [_ServerReveal]: it may wait for the drawings.
      _StoryPage.server => [],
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
      _StoryPage.server => _ServerPage(recap: recap, others: others),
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

/// A number counting up to [value], [from] 0 by default.
class _CountUp extends StatelessWidget {
  const _CountUp({
    required this.value,
    required this.style,
    this.from = 0,
    this.prefix = '',
    this.suffix = '',
  });

  final int value;
  final int from;
  final TextStyle? style;
  final String prefix;
  final String suffix;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: from.toDouble(), end: value.toDouble()),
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
    return _GridPage(
      caption: 'This season you drew',
      count: drawings.length,
      grid: _DrawingsReveal(drawings: drawings),
    );
  }
}

/// The entire server's drawings: on from your own ([_DrawingsPage]), all
/// zoomed out, the camera zooms out further until everyone's show.
///
/// It waits for all of their cards to be ready ([_SmallCards.isReady]), so
/// none shows up blank and fills in later: usually they are by now.
class _ServerPage extends StatefulWidget {
  const _ServerPage({required this.recap, required this.others});

  final SeasonRecap recap;
  final _SmallCards others;

  @override
  State<_ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<_ServerPage> {
  /// How long it waits for the cards at most: on a very slow connection the
  /// missing ones fill in as they come.
  static const _longest = Duration(seconds: 10);

  late bool _waiting = !widget.others.isReady;
  Timer? _patience;

  @override
  void initState() {
    super.initState();
    if (!_waiting) return;
    widget.others
      ..hurry = true
      ..addListener(_check);
    _patience = Timer(_longest, _start);
  }

  void _check() {
    if (widget.others.isReady) _start();
  }

  void _start() {
    _stopWaiting();
    setState(() => _waiting = false);
  }

  void _stopWaiting() {
    _patience?.cancel();
    widget.others
      ..hurry = false
      ..removeListener(_check);
  }

  @override
  void dispose() {
    if (_waiting) _stopWaiting();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final yours = widget.recap.you.drawings;
    final count = widget.recap.serverDrawings;
    if (count == 0) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Pop(child: Icon(Icons.groups_rounded, size: 80, color: Colors.white)),
          _Headline('The entire server is still sharpening its pencils', delay: 200),
        ],
      );
    }
    return _GridPage(
      caption: yours.isEmpty ? 'The entire server drew' : 'While the entire server drew',
      count: count,
      from: yours.length,
      waiting: _waiting,
      grid: _ServerReveal(drawings: yours, others: widget.others, waiting: _waiting),
    );
  }
}

/// A page with a [grid] of cards under how many there are ([count]).
class _GridPage extends StatelessWidget {
  const _GridPage({
    required this.caption,
    required this.count,
    required this.grid,
    this.from = 0,
    this.waiting = false,
  });

  final String caption;
  final int count;

  /// Where the count starts.
  final int from;

  /// Whether the cards are still on their way: a spinner stands in for the
  /// count until they're there.
  final bool waiting;
  final Widget grid;

  @override
  Widget build(BuildContext context) {
    // Laid out from the bottom up, so the cards are painted first: close up,
    // they run under the headline rather than over it.
    return Column(
      // Its texts come in again on the next page of the same scene.
      key: ValueKey(caption),
      mainAxisSize: MainAxisSize.min,
      verticalDirection: VerticalDirection.up,
      children: [
        Flexible(child: grid),
        const SizedBox(height: 20),
        _Headline(count == 1 ? 'challenger' : 'challengers', delay: 300),
        _Pop(
          delay: 150,
          child: waiting
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    // As tall as the count, so nothing moves once it shows.
                    ExcludeSemantics(
                      child: Opacity(opacity: 0, child: Text('0', style: _bigNumber(context))),
                    ),
                    const CircularProgressIndicator(color: Colors.white),
                  ],
                )
              : _CountUp(value: count, from: from, style: _bigNumber(context)),
        ),
        _Caption(caption),
      ],
    );
  }
}

/// How your drawings are laid out as a grid of cards: the biggest that fit
/// them all.
class _Grid {
  factory _Grid(int count, BoxConstraints constraints) {
    final (width, height) = viewOf(constraints);
    var card = 80.0;
    var columns = 1;
    while (true) {
      columns = max(1, ((width + gap) / (card + gap)).floor());
      final rows = (count / columns).ceil();
      if (card <= 16 || rows * (card / cardAspectRatio + gap) - gap <= height) break;
      card -= 2;
    }
    return _Grid._(count, card, min(count, columns), (count / columns).ceil());
  }

  _Grid._(this.count, this.card, this.columns, this.rows);

  static const gap = 6.0;

  /// The space there is for a grid.
  static (double, double) viewOf(BoxConstraints constraints) => (
    constraints.maxWidth.isFinite ? constraints.maxWidth : 400.0,
    constraints.maxHeight.isFinite ? constraints.maxHeight : 400.0,
  );

  final int count;

  /// A card's width.
  final double card;
  final int columns;
  final int rows;

  double get cardHeight => card / cardAspectRatio;

  /// From one card to the next, across and down.
  Offset get step => Offset(card + gap, cardHeight + gap);
  Size get size => Size(columns * step.dx - gap, rows * step.dy - gap);

  /// How much bigger the first card is close up: enough to fill most of the
  /// view.
  double get close => max(1.0, min(size.width * 0.7 / card, size.height * 0.7 / cardHeight));

  /// Each card's tilt, the same every time.
  late final List<double> tilts = _tilts(count);

  static List<double> _tilts(int count) {
    final random = Random(count);
    return [for (var i = 0; i < count; i++) (random.nextDouble() - 0.5) * 0.25];
  }
}

/// The cards popping up in a reveal sound one at a time, at most every
/// 60 ms, so a big mosaic patters rather than roars.
class _Patter {
  var _popped = 0;
  var _poppedAt = -1.0;

  /// At [t] of a reveal [length] long, whose cards pop up at [appears], in
  /// order.
  void at(double t, Duration length, List<double> appears) {
    var shown = _popped;
    while (shown < appears.length && appears[shown] <= t) {
      shown++;
    }
    if (shown == _popped) return;
    _popped = shown;
    if (t - _poppedAt < 60 / length.inMilliseconds) return;
    _poppedAt = t;
    sound.recapPop();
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

  /// When each card pops up, as a share of the animation.
  late final _appears = [
    for (var i = 0; i < widget.drawings.length; i++)
      i == 0 ? 0.0 : _zoomFrom + (_lastCard - _zoomFrom) * i / widget.drawings.length,
  ];
  final _patter = _Patter();

  @override
  void initState() {
    super.initState();
    _camera.addListener(() => _patter.at(_camera.value, _camera.duration!, _appears));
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final grid = _Grid(drawings.length, constraints);
        final close = grid.close;
        final first = Offset(grid.card / 2, grid.cardHeight / 2);
        final center = grid.size.center(Offset.zero);
        // Not clipped: close up, the cards run off to the screen's edges.
        return SizedBox.fromSize(
          size: grid.size,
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
              return Transform(
                transform: _cameraOn(focus, scale, center),
                child: _CardGrid(
                  grid: grid,
                  drawings: drawings,
                  popOf: (i) => ((t - _appears[i]) / 0.08).clamp(0.0, 1.0),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// A camera that shows [focus] at [center], at [scale].
Matrix4 _cameraOn(Offset focus, double scale, Offset center) =>
    Matrix4.translationValues(center.dx, center.dy, 0)
        .multiplied(Matrix4.diagonal3Values(scale, scale, 1))
        .multiplied(Matrix4.translationValues(-focus.dx, -focus.dy, 0));

/// Your drawings on their [grid], laid out as big as close up
/// ([_Grid.close]).
class _CardGrid extends StatelessWidget {
  const _CardGrid({required this.grid, required this.drawings, this.popOf});

  final _Grid grid;
  final List<CharacterCard> drawings;

  /// How far each card has popped up, from 0 to 1; all of them by default.
  final double Function(int i)? popOf;

  @override
  Widget build(BuildContext context) {
    final close = grid.close;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (i, drawing) in drawings.indexed)
          Positioned(
            left: (i % grid.columns) * grid.step.dx * close,
            top: (i ~/ grid.columns) * grid.step.dy * close,
            width: grid.card * close,
            child: Builder(
              builder: (context) {
                final pop = popOf?.call(i) ?? 1.0;
                return Opacity(
                  opacity: pop,
                  child: Transform.scale(
                    scale: _popScale(pop),
                    child: Transform.rotate(
                      angle: grid.tilts[i],
                      child: _Card(card: drawing, width: grid.card * close),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// How big a card is as it pops up, [pop] from 0 to 1.
double _popScale(double pop) => 0.4 + 0.6 * Curves.easeOutBack.transform(pop);

/// Everyone's drawings as one grid: it starts as [_DrawingsReveal] ends, on
/// all of yours, then the camera zooms out further while the other players'
/// pop up around them in waves, as they come into view. Yours stay in the
/// middle. Without any of yours, it starts close on the server's
/// first instead.
class _ServerReveal extends StatefulWidget {
  const _ServerReveal({required this.drawings, required this.others, required this.waiting});

  final List<CharacterCard> drawings;
  final _SmallCards others;

  /// Holds the camera where it starts.
  final bool waiting;

  @override
  State<_ServerReveal> createState() => _ServerRevealState();
}

class _ServerRevealState extends State<_ServerReveal> with SingleTickerProviderStateMixin {
  late final _camera = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
  final _patter = _Patter();
  var _chimed = false;

  /// The layout for [_laidOutFor], worked out once.
  _ServerGrid? _layout;
  (double, double)? _laidOutFor;

  @override
  void initState() {
    super.initState();
    _camera.addListener(() {
      if (_layout case final layout?) {
        _patter.at(_camera.value, _camera.duration!, layout.pops);
      }
      if (_chimed || _camera.value < _ServerGrid._lastCard) return;
      _chimed = true;
      sound.reward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(_ServerReveal old) {
    super.didUpdateWidget(old);
    _start();
  }

  void _start() {
    if (_camera.isDismissed && !widget.waiting) {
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final view = _Grid.viewOf(constraints);
        if (_laidOutFor != view) {
          _laidOutFor = view;
          _layout = _ServerGrid(drawings.length, widget.others.length, constraints);
        }
        final layout = _layout!;
        final grid = layout.yours;
        // Built once: only the camera moves over them.
        final yours = drawings.isEmpty
            ? null
            : Transform.scale(
                scale: 1 / grid.close,
                alignment: Alignment.topLeft,
                child: _CardGrid(grid: grid, drawings: drawings),
              );
        return AnimatedBuilder(
          animation: _camera,
          builder: (context, yours) {
            final zoom = _ServerGrid.zoomAt(_camera.value);
            // The grid takes the space it needs, so the headline makes room.
            final size = Size.lerp(layout.startSize, layout.endSize, zoom)!;
            return SizedBox.fromSize(
              size: size,
              child: Transform(
                transform: _cameraOn(
                  Offset.lerp(layout.startFocus, layout.endFocus, zoom)!,
                  layout.scaleAt(zoom),
                  size.center(Offset.zero),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(painter: _ServerPainter(layout, widget.others, _camera)),
                    ),
                    if (yours != null)
                      Positioned(
                        left: 0,
                        top: 0,
                        width: grid.size.width,
                        height: grid.size.height,
                        // Gone once the small ones cover them.
                        child: Opacity(opacity: layout.smallAt(zoom) == 1 ? 0 : 1, child: yours),
                      ),
                    if (yours != null)
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _ServerPainter(layout, widget.others, _camera, yours: true),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
          child: yours,
        );
      },
    );
  }
}

/// Where everyone's cards go around yours: the cells of your grid
/// ([_Grid]), carried on in every direction, as many as fit the view best.
/// Positions are from your first card's corner, at your grid's size.
class _ServerGrid {
  factory _ServerGrid(int yours, int others, BoxConstraints constraints) {
    // Without any of yours, the server's first stands in for them.
    final middle = max(1, yours);
    final grid = _Grid(middle, constraints);
    final (width, height) = _Grid.viewOf(constraints);
    final step = grid.step;
    final count = yours + others;
    double scaleOf(int columns, int rows) =>
        min(1, min(width / (columns * step.dx - _Grid.gap), height / (rows * step.dy - _Grid.gap)));
    int rowsOf(int columns) => max(grid.rows, (count / columns).ceil());
    // The number of columns that shows them biggest, the most on a tie.
    var columns = grid.columns;
    for (var c = columns + 1; c <= max(count, grid.columns); c++) {
      if (scaleOf(c, rowsOf(c)) >= scaleOf(columns, rowsOf(columns))) columns = c;
    }
    final rows = rowsOf(columns);
    final left = -((columns - grid.columns) ~/ 2);
    final top = -((rows - grid.rows) ~/ 2);
    bool taken(int x, int y) =>
        x >= 0 && x < grid.columns && y >= 0 && y * grid.columns + x < middle;
    final cells = [
      if (yours == 0 && others > 0) (0, 0),
      for (var y = top; y < top + rows; y++)
        for (var x = left; x < left + columns; x++)
          if (!taken(x, y)) (x, y),
    ].take(others).toList();
    final bounds = Rect.fromLTWH(
      left * step.dx,
      top * step.dy,
      columns * step.dx - _Grid.gap,
      rows * step.dy - _Grid.gap,
    );
    final closeUp = yours > 0
        ? 1.0
        : max(1.0, min(width * 0.7 / grid.card, height * 0.7 / grid.cardHeight));
    return _ServerGrid._(
      yours: grid,
      yourCount: yours,
      cells: cells,
      view: Size(width, height),
      bounds: bounds,
      startScale: closeUp,
      endScale: scaleOf(columns, rows),
    );
  }

  _ServerGrid._({
    required this.yours,
    required this.yourCount,
    required this.cells,
    required this.view,
    required this.bounds,
    required this.startScale,
    required this.endScale,
  });

  final _Grid yours;

  /// How many of the grid's cards are yours.
  final int yourCount;

  /// The other players' cells, from your first card's.
  final List<(int, int)> cells;
  final Size view;

  /// Around all the cells.
  final Rect bounds;

  /// The camera's scale on your cards alone, and on everyone's.
  final double startScale;
  final double endScale;

  Size get startSize => yours.size * startScale;
  Size get endSize => bounds.size * endScale;
  Offset get startFocus => yours.size.center(Offset.zero);
  Offset get endFocus => bounds.center;

  /// When the camera starts zooming out, as a share of the animation.
  static const _zoomFrom = 0.08;

  /// When the last card pops up.
  static const _lastCard = 0.88;

  /// How far the camera has zoomed out at [t] of the animation.
  static double zoomAt(double t) =>
      Curves.easeInOutCubic.transform(((t - _zoomFrom) / (1 - _zoomFrom)).clamp(0.0, 1.0));

  /// The camera's scale at [zoom]: shrinking by the same share all along.
  double scaleAt(double zoom) => startScale * pow(endScale / startScale, zoom);

  /// How much of your cards' small images shows at [zoom], in place of the
  /// ones shown close up.
  double smallAt(double zoom) => ((0.65 - scaleAt(zoom)) / 0.15).clamp(0.0, 1.0);

  Offset centerOf((int, int) cell) => Offset(
    cell.$1 * yours.step.dx + yours.card / 2,
    cell.$2 * yours.step.dy + yours.cardHeight / 2,
  );

  /// When each of [cells] pops up, as a share of the animation: as the
  /// camera zooms out far enough to show it, ring by ring.
  late final List<double> appears = () {
    // When the camera shows this far from its middle, step by step.
    const steps = 200;
    final reach = [for (var i = 0; i <= steps; i++) 1 / scaleAt(zoomAt(i / steps))];
    return [
      for (final (i, cell) in cells.indexed)
        if (yourCount == 0 && i == 0)
          0.0
        else
          () {
            final from = centerOf(cell) - startFocus;
            final distance = max(from.dx.abs() / view.width, from.dy.abs() / view.height) * 2;
            var at = 0;
            while (at < steps && reach[at] < distance) {
              at++;
            }
            // Those in view from the start come from the middle out too.
            return min(_lastCard, max(at / steps, _zoomFrom + 0.2 * min(1.0, distance)) + 0.02);
          }(),
    ];
  }();

  /// [appears] in order.
  late final List<double> pops = [...appears]..sort();

  late final List<double> tilts = _Grid._tilts(cells.length);
}

/// Paints the other players' cards of [layout] as they pop up, or yours
/// ([yours]). One painter for hundreds of cards, so they stay smooth.
class _ServerPainter extends CustomPainter {
  _ServerPainter(this.layout, this.others, this.camera, {this.yours = false})
    : super(repaint: Listenable.merge([camera, others]));

  final _ServerGrid layout;
  final _SmallCards others;
  final Animation<double> camera;

  /// Paints your cards, small, over the ones shown close up: shrunk that
  /// far, those would lose their lines.
  final bool yours;

  @override
  void paint(Canvas canvas, Size size) {
    final t = camera.value;
    final grid = layout.yours;
    final sprites = _Sprites(others, grid.card);
    if (yours) {
      final opacity = layout.smallAt(_ServerGrid.zoomAt(t));
      if (opacity == 0) return;
      for (var i = 0; i < layout.yourCount; i++) {
        final center = layout.centerOf((i % grid.columns, i ~/ grid.columns));
        sprites.add(i, center, grid.tilts[i], 1, opacity);
      }
    } else {
      for (final (i, cell) in layout.cells.indexed) {
        final appears = layout.appears[i];
        final pop = appears == 0 ? 1.0 : ((t - appears) / 0.1).clamp(0.0, 1.0);
        if (pop == 0) continue;
        sprites.add(
          layout.yourCount + i,
          layout.centerOf(cell),
          layout.tilts[i],
          _popScale(pop),
          pop,
        );
      }
    }
    sprites.paint(canvas);
  }

  @override
  bool shouldRepaint(_ServerPainter old) => old.layout != layout || old.others != others;
}

/// The cards one frame shows, painted sheet by sheet ([_SmallCards]).
class _Sprites {
  _Sprites(this.cards, this.width);

  final _SmallCards cards;

  /// A card's width at scale 1.
  final double width;
  final _bySheet = <int, (List<RSTransform>, List<Rect>, List<Color>)>{};

  void add(int card, Offset center, double tilt, double scale, double opacity) {
    final source = cards.slotOf(card);
    final (transforms, sources, colors) = _bySheet[card ~/ _SmallCards.perSheet] ??= ([], [], []);
    transforms.add(
      RSTransform.fromComponents(
        rotation: tilt,
        scale: scale * width / source.width,
        anchorX: source.width / 2,
        anchorY: source.height / 2,
        translateX: center.dx,
        translateY: center.dy,
      ),
    );
    sources.add(source);
    colors.add(Color.fromRGBO(255, 255, 255, opacity));
  }

  void paint(Canvas canvas) {
    for (final MapEntry(key: sheet, value: (transforms, sources, colors)) in _bySheet.entries) {
      canvas.drawAtlas(
        cards.sheet(sheet),
        transforms,
        sources,
        colors,
        BlendMode.modulate,
        null,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
  }
}

/// Everyone's challengers as small images of their cards, for a grid of
/// hundreds: yours first, then the other players'. They share sheets of
/// [perSheet], drawn one after another as their sketches load, which is a
/// lot faster than an image each. Tells its listeners when more are ready.
class _SmallCards extends ChangeNotifier {
  _SmallCards(SeasonRecap recap)
    : length = recap.others.length,
      _sketches = [
        for (final card in recap.you.drawings) card.sketch,
        for (final _ in recap.others) null,
      ],
      // About as many pixels in all, however many cards; without any of
      // yours, the first is seen close up.
      _width = sqrt(
        _pixels / max(1, recap.serverDrawings) * cardAspectRatio,
      ).clamp(recap.you.drawings.isEmpty ? 96 : 48, 240).ceilToDouble() {
    final yours = recap.you.drawings.length;
    for (var n = 0; n * perSheet < _sketches.length; n++) {
      final cards = _cardsOf(n);
      final others = [
        for (final i in cards)
          if (i >= yours) i,
      ];
      _loading[n] = others.length;
      for (final i in others) {
        recap.others[i - yours].then((sketch) {
          if (_disposed) return;
          _sketches[i] = sketch;
          _loading[n] = _loading[n]! - 1;
          _drawNext();
        });
      }
    }
    _drawNext();
  }

  static const _pixels = 3000000;

  /// How many cards share a sheet, and how many of them side by side.
  static const perSheet = 8;
  static const _across = 4;

  /// Between the cards of a sheet, so none shows at another's edge.
  static const _gap = 4.0;

  /// How many the other players drew.
  final int length;

  /// Everyone's; null while one is loading, or if it couldn't be loaded.
  final List<Sketch?> _sketches;

  /// How many sketches each sheet still waits for, until it's drawn.
  final _loading = <int, int>{};
  final _sheets = <int, ui.Image>{};

  /// A card's width on its sheet, in pixels.
  final double _width;
  double get _height => (_width / cardAspectRatio).ceilToDouble();

  Timer? _drawing;
  var _disposed = false;

  /// Whether every card is drawn; one whose sketch couldn't be loaded stays
  /// blank.
  bool get isReady => _loading.isEmpty;

  /// Draws the sheets without a pause, while a page waits for them.
  bool hurry = false;

  Iterable<int> _cardsOf(int sheet) => [
    for (var i = sheet * perSheet; i < min((sheet + 1) * perSheet, _sketches.length); i++) i,
  ];

  /// Where card [i] is on its sheet.
  Rect slotOf(int i) => Rect.fromLTWH(
    (i % _across) * (_width + _gap),
    (i % perSheet ~/ _across) * (_height + _gap),
    _width,
    _height,
  );

  /// Sheet [n], blank cards until it's drawn.
  ui.Image sheet(int n) => _sheets[n] ?? _blank;
  late final ui.Image _blank = _sheet(List.filled(perSheet, null));

  /// Draws the next sheet whose sketches are all there, in a moment: one at a
  /// time, to leave room for the animations.
  void _drawNext() {
    if (_drawing != null || !_loading.containsValue(0)) return;
    _drawing = Timer(Duration(milliseconds: hurry ? 1 : 40), () {
      _drawing = null;
      final n = _loading.entries.firstWhere((sheet) => sheet.value == 0).key;
      _loading.remove(n);
      _sheets[n] = _sheet([for (final i in _cardsOf(n)) _sketches[i]]);
      _drawNext();
      notifyListeners();
    });
  }

  ui.Image _sheet(List<Sketch?> sketches) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final (i, sketch) in sketches.indexed) {
      final slot = slotOf(i);
      canvas
        ..save()
        ..translate(slot.left, slot.top);
      _paintCard(canvas, sketch);
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final size = slotOf(perSheet - 1).bottomRight;
    try {
      return picture.toImageSync(size.dx.ceil(), size.dy.ceil());
    } finally {
      picture.dispose();
    }
  }

  /// A card with [sketch], like [CardboardCard] small.
  void _paintCard(Canvas canvas, Sketch? sketch) {
    final size = Size(_width, _height);
    // As thin as on a card of 80.
    final unit = _width / 80;
    final card = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(3 * unit));
    canvas
      ..drawRRect(card, Paint()..color = AppPalette.cardboardEdge)
      ..drawRRect(card.deflate(unit), Paint()..color = AppPalette.cardboard);
    if (sketch == null) return;
    final padding = 2 * unit;
    canvas.translate(padding, padding);
    SketchPainter([
      for (final mark in sketch.marks) _coarse(mark),
    ]).paint(canvas, Size(size.width - 2 * padding, size.height - 2 * padding));
  }

  /// [mark] without the points too close together to tell apart this small.
  SketchMark _coarse(SketchMark mark) => switch (mark) {
    Stroke() => Stroke(color: mark.color, width: mark.width, points: _apart(mark.points)),
    Fill() => Fill(
      color: mark.color,
      contours: [
        for (final contour in mark.contours)
          if (_apart(contour) case final points) points.length < 3 ? contour : points,
      ],
    ),
  };

  List<Offset> _apart(List<Offset> points) {
    if (points.length < 3) return points;
    final apart = [points.first];
    for (final point in points.skip(1).take(points.length - 2)) {
      if ((point - apart.last).distance * _width >= 1.2) apart.add(point);
    }
    return apart..add(points.last);
  }

  @override
  void dispose() {
    _disposed = true;
    _drawing?.cancel();
    for (final sheet in _sheets.values) {
      sheet.dispose();
    }
    super.dispose();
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
