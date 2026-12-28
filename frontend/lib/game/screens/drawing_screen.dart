import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../theme/palette.dart';
import '../game_session.dart';
import '../rules/daily_loop.dart';
import '../rules/models.dart';
import '../rules/themes.dart';
import '../sound.dart';
import '../widgets/card_art.dart';
import '../widgets/drawing_keys.dart';
import '../widgets/sketch_canvas.dart';
import '../widgets/themed_background.dart';
import '../../platform/leave_guard.dart';

class DrawingResult {
  const DrawingResult(this.sketch, this.title, {this.hurries = const []});

  final Sketch sketch;
  final String title;

  /// The hurries sent against this drawing, with their messages, in the
  /// order they hit.
  final List<HurryPlan> hurries;

  /// Who sent them, in the order they hit.
  List<String> get hurriedBy => [for (final hurry in hurries) hurry.by];
}

/// Timed drawing of a single character. Pops with a [DrawingResult].
/// Throwing the drawing away to draw it again, for stars: see
/// [DrawingScreen.retry].
class DrawingRetry {
  const DrawingRetry({required this.stars, required this.starsOwned, required this.pay});

  /// What a retry costs now; null once there are none left.
  final int? Function() stars;

  /// The stars you have to pay with.
  final int Function() starsOwned;

  /// Pays for it; completes with whether it worked.
  final Future<bool> Function() pay;
}

class DrawingScreen extends StatefulWidget {
  const DrawingScreen({
    super.key,
    required this.subject,
    required this.prompt,
    required this.hint,
    required this.rarity,
    this.description,
    this.initialTitle = '',
    this.titleLocked = false,
    this.reference,
    this.theme,
    this.christmas = false,
    this.timeLimit,
    this.hurries = const [],
    this.noBackingOut = false,
    this.expired,
    this.nameplate = false,
    this.startOnReady = false,
    this.save,
    this.then,
    this.retry,
  });

  final String subject;
  final String prompt;
  final String hint;
  final Rarity rarity;

  /// The description the prompt was written for, e.g. "Who is a sauna
  /// regular?", shown above it.
  final String? description;
  final String initialTitle;

  /// The title was given by a prompt and can't be changed.
  final bool titleLocked;

  /// A drawing to build on, shown next to the canvas.
  final Sketch? reference;
  final DailyTheme? theme;

  /// Decorates the [theme]'s scenery, see [ThemedBackground].
  final bool christmas;

  /// Overrides the [rarity]'s drawing time, e.g. for challengers.
  final Duration? timeLimit;

  /// Hurries other players sent, revealed only while drawing as they hit.
  final List<HurryPlan> hurries;

  /// Once the timer runs, there's no leaving before the drawing is done, so
  /// it can't be started over: no back button, and on the web the browser
  /// asks before the page is closed or reloaded. If time runs out with
  /// nothing drawn, leaving is allowed again.
  final bool noBackingOut;

  /// Whether the drawing can't be saved any more, however often Done tries:
  /// then [noBackingOut] no longer holds. Asked after [save] failed.
  final bool Function()? expired;

  /// Shows [subject] and the [initialTitle] in a compact blue nameplate, as
  /// the character will appear, instead of the [prompt] text.
  final bool nameplate;

  /// The clock waits for a Ready button on the canvas, so the prompt and
  /// its info can be read first. Until then, nothing can be drawn and
  /// leaving is allowed.
  final bool startOnReady;

  /// Saves the drawing once Done is pressed, e.g. uploads it: the clock
  /// stops and the screen says it's saving until it's done. Completes with
  /// whether it worked; if not, the screen stays for Done to try again.
  final Future<bool> Function(DrawingResult result)? save;

  /// The screen that takes this one's place once the drawing is done (and
  /// saved), e.g. its recap; without it, the screen pops with the result.
  final Widget Function(DrawingResult result)? then;

  /// Once time is up, before Done sends the drawing, a Draw again button
  /// throws it away for stars and starts it over: a clean canvas, the full
  /// time, the hurries hitting again. Done before time is up stops the
  /// clock first, to offer it, if the stars are there for it; Done again
  /// sends the drawing. Without it, there's no retry.
  final DrawingRetry? retry;

  /// How many drawing screens are open: a reload would lose the drawing.
  static ValueListenable<int> get open => _open;
  static final _open = ValueNotifier(0);

  @override
  State<DrawingScreen> createState() => _DrawingScreenState();
}

class _DrawingScreenState extends State<DrawingScreen> with SingleTickerProviderStateMixin {
  final _pad = SketchPadController();
  late final _title = TextEditingController(text: widget.initialTitle);
  // From `clock`, so tests can control the time.
  final _stopwatch = clock.stopwatch();
  late final AnimationController _shake;
  Timer? _ticker;
  bool _timeUp = false;

  /// Done was pressed before time was up while a retry is on offer: the
  /// clock stopped and the canvas closed, see [DrawingScreen.retry]. Done
  /// again sends the drawing.
  bool _stoppedEarly = false;

  /// The drawing time is over, ran out or stopped early with Done.
  bool get _over => _timeUp || _stoppedEarly;
  bool _done = false;
  final _leaveGuard = LeaveGuard();

  /// Whether leaving now would let the drawing be started over.
  /// Whether the clock was started, see [DrawingScreen.startOnReady].
  late bool _started = !widget.startOnReady;

  bool get _locked =>
      widget.noBackingOut &&
      _limit != null &&
      _started &&
      !_done &&
      !(_timeUp && _pad.isEmpty) &&
      !(widget.expired?.call() ?? false);

  /// How many of the hurries hit so far, and the time they took away.
  int _hits = 0;
  Duration _cut = Duration.zero;

  /// When the last hurry hit; its banner shows for [_bannerTime] for each
  /// of its messages, one after another (and at least once).
  Duration? _hitAt;

  /// The first of the hurries that hit at [_hitAt].
  int _bannerFrom = 0;
  static const _bannerTime = Duration(seconds: 3);

  bool get _hurried => _hits > 0;

  /// The hurries that hit at [_hitAt], and those of them with a message.
  List<HurryPlan> get _bannerHurries => widget.hurries.sublist(_bannerFrom, _hits);
  List<HurryPlan> get _bannerMessages => [
    for (final hurry in _bannerHurries)
      if (hurry.message != null) hurry,
  ];

  Duration get _sinceHit => _stopwatch.elapsed - _hitAt!;

  bool get _showBanner =>
      _hitAt != null && !_over && _sinceHit < _bannerTime * max(1, _bannerMessages.length);

  Duration? get _limit => widget.timeLimit ?? widget.rarity.drawTime;

  /// The whole seconds left at the last tick, for the ticking sound.
  int? _secondsHeard;

  Duration get _remaining {
    final left = _limit! - _cut - _stopwatch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void initState() {
    super.initState();
    DrawingScreen._open.value++;
    // Created up front: creating it lazily in dispose() would fail.
    _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _shownPadState = _padState();
    _pad.addListener(_padChanged);
    _title.addListener(_rebuild);
    sound.duck();
    if (_started) {
      _startClock();
    } else {
      _pad.lock();
    }
  }

  void _startClock() {
    if (_limit != null) {
      _stopwatch.start();
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    }
    if (_locked) _leaveGuard.enable();
  }

  /// Ready: the canvas opens and the clock starts.
  void _ready() {
    setState(() => _started = true);
    _pad.unlock();
    _startClock();
  }

  void _rebuild() => setState(() {});

  /// What the screen shows of the pad: its buttons and Done.
  Object _padState() =>
      (_pad.canUndo, _pad.canRedo, _pad.isEmpty, _pad.color, _pad.width, _pad.tool, _pad.enabled);

  late Object _shownPadState;

  /// The pad tells of every move of the finger; the screen only rebuilds
  /// when its buttons change, the pad repaints by itself.
  void _padChanged() {
    final state = _padState();
    if (state == _shownPadState) return;
    _shownPadState = state;
    setState(() {});
  }

  /// Ticks with the clock, for the clock and the hurry banner alone.
  final _clock = ValueNotifier(0);

  void _tick() {
    // Each hurry takes away the same time when it hits; with many, several
    // can hit at once.
    final before = _hits;
    while (_hits < widget.hurries.length && _remaining <= widget.hurries[_hits].left) {
      _cut += Hurries.cut;
      _hits++;
    }
    if (_hits > before) {
      _bannerFrom = before;
      _hitAt = _stopwatch.elapsed;
      _shake.forward(from: 0);
      setState(() {});
    }
    _tickSound();
    if (_remaining == Duration.zero) {
      sound.timeUp();
      _ticker?.cancel();
      _stopwatch.stop();
      _pad.lock();
      _timeUp = true;
      if (!_locked) _leaveGuard.disable();
      setState(() {});
    }
    _clock.value++;
  }

  /// A tick each second of the clock, a sharper beep each of the last 10.
  void _tickSound() {
    final seconds = (_remaining.inMilliseconds + 999) ~/ 1000;
    if (seconds == _secondsHeard) return;
    final first = _secondsHeard == null;
    _secondsHeard = seconds;
    if (first || seconds == 0) return;
    seconds <= 10 ? sound.timerFinal() : sound.timerTick();
  }

  @override
  void dispose() {
    DrawingScreen._open.value--;
    sound.unduck();
    _leaveGuard.disable();
    _ticker?.cancel();
    _shake.dispose();
    _pad.dispose();
    _title.dispose();
    _clock.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_pad.isEmpty && !_saving;

  /// Retry: once the stars are paid, the drawing is thrown away and it all
  /// starts over, hurries included.
  Future<void> _retry(int stars) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Draw it again?'),
        content: Text(
          'Your drawing is thrown away and you draw this prompt again, with the full time. '
          'This costs $stars ${stars == 1 ? 'star' : 'stars'}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep this one'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Draw again for $stars ★'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _saving || _done) return;
    final paid = await widget.retry!.pay();
    if (!paid || !mounted) return;
    _ticker?.cancel();
    _stopwatch
      ..stop()
      ..reset();
    _pad.reset();
    _pad.unlock();
    setState(() {
      _timeUp = false;
      _stoppedEarly = false;
      _hits = 0;
      _cut = Duration.zero;
      _hitAt = null;
      _bannerFrom = 0;
      _secondsHeard = null;
    });
    _startClock();
  }

  /// Done: a title given by the prompt goes with it as is, otherwise it's
  /// asked for now, so typing it never takes room from the canvas.
  Future<void> _finish() async {
    if (!widget.titleLocked) {
      final title = await _askTitle();
      if (title == null || !mounted) return;
      _title.text = title;
    }
    if (!_over && _canRetry) {
      _stopEarly();
      return;
    }
    _submit();
  }

  /// Whether a retry is on offer now and the stars are there for it.
  bool get _canRetry {
    final retry = widget.retry;
    if (retry == null) return false;
    final stars = retry.stars();
    return stars != null && retry.starsOwned() >= stars;
  }

  /// Done before time is up, with a retry on offer: the clock stops and the
  /// canvas closes, for the player to draw again or press Done to send it.
  void _stopEarly() {
    _ticker?.cancel();
    _stopwatch.stop();
    _pad.lock();
    setState(() => _stoppedEarly = true);
  }

  /// Asks for the drawing's title; null if they'd rather keep drawing.
  Future<String?> _askTitle() => showDialog<String>(
    context: context,
    builder: (_) => _TitleDialog(initial: _title.text),
  );

  /// Whether the drawing is being saved, see [DrawingScreen.save].
  bool _saving = false;

  Future<void> _submit() async {
    final result = DrawingResult(_pad.toSketch(), _title.text.trim(), hurries: widget.hurries);
    // The drawing is done: the clock stops and the canvas closes.
    _ticker?.cancel();
    _stopwatch.stop();
    if (widget.save case final save?) {
      _pad.lock();
      setState(() => _saving = true);
      final saved = await save(result);
      if (!mounted) return;
      setState(() => _saving = false);
      // Done tries again; there's still no backing out, unless it's too late.
      if (!saved) {
        if (!_locked) _leaveGuard.disable();
        return;
      }
    }
    _done = true;
    sound.drawingSaved();
    _leaveGuard.disable();
    final navigator = Navigator.of(context);
    if (widget.then case final then?) {
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => then(result)),
        result: result,
      );
    } else {
      navigator.pop(result);
    }
  }

  void _blockedBack() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            "The clock is running: finish your drawing and press Done. There's no starting over.",
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final locked = _locked;
    // No app bar: the top bar holds the way back, who to draw and the
    // clock, so the canvas gets all the height it can.
    final body = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _topBar(context, locked),
                const SizedBox(height: 6),
                Expanded(child: _canvas()),
                const SizedBox(height: 6),
                _toolbar(context),
              ],
            ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !locked,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _blockedBack();
      },
      child: Scaffold(
        body: DrawingKeys(
          controller: _pad,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.theme == null
                  ? body
                  : ThemedBackground(
                      theme: widget.theme!,
                      christmas: widget.christmas,
                      child: body,
                    ),
              if (_saving) const _Saving(),
            ],
          ),
        ),
      ),
    );
  }

  /// Back (unless there's no backing out), who and what to draw, more
  /// about the prompt behind a button, and the clock.
  /// A hurry's banner floats over it as it hits.
  Widget _topBar(BuildContext context, bool locked) {
    final canLeave = !locked && (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final info = widget.nameplate || widget.description != null;
    return Stack(children: [_topBarCard(context, canLeave, info), _hurryBanner(context)]);
  }

  Widget _topBarCard(BuildContext context, bool canLeave, bool info) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.fromLTRB(canLeave ? 0 : 8, 6, 8, 6),
        child: Row(
          children: [
            if (canLeave) const BackButton(),
            if (widget.reference != null) ...[
              SizedBox(
                width: 40,
                child: Tooltip(
                  message: 'Your original drawing',
                  child: CardboardCard(child: SketchView(widget.reference!)),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: widget.nameplate
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Nameplate(
                        name: widget.subject,
                        title: widget.initialTitle,
                        rarity: widget.rarity,
                        nameFirst: true,
                        compact: true,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${widget.subject} · ${widget.prompt}',
                                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            StarRow(rarity: widget.rarity, size: 14),
                          ],
                        ),
                        Text(
                          widget.hint,
                          style: textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
            ),
            if (info)
              IconButton(
                onPressed: _showInfo,
                tooltip: 'About this prompt',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.info_outline_rounded),
              ),
            const SizedBox(width: 4),
            _timer(context),
          ],
        ),
      ),
    );
  }

  /// The prompt's question and where it's from, kept out of the way.
  void _showInfo() {
    final textTheme = Theme.of(context).textTheme;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(widget.nameplate ? widget.subject : '${widget.subject} · ${widget.prompt}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.nameplate) Text(widget.initialTitle, style: textTheme.titleMedium),
            if (widget.description case final description?) ...[
              const SizedBox(height: 8),
              Text(description, style: textTheme.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
            ],
            const SizedBox(height: 8),
            Text(widget.hint, style: textTheme.bodyMedium),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Back to drawing'),
          ),
        ],
      ),
    );
  }

  Widget _timer(BuildContext context) => ValueListenableBuilder(
    valueListenable: _clock,
    builder: (context, _, _) => _clockFace(context),
  );

  Widget _clockFace(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_limit == null) {
      return const Tooltip(
        message: 'No time limit',
        child: SizedBox.square(dimension: 48, child: Icon(Icons.all_inclusive_rounded)),
      );
    }
    final remaining = _remaining;
    final urgent = remaining.inSeconds < 10;
    final total = _limit! - _cut;
    final seconds = remaining.inMilliseconds / 1000;
    final label = '${remaining.inMinutes}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')}';
    return AnimatedBuilder(
      animation: _shake,
      builder: (context, child) => Transform.translate(
        offset: Offset(sin(_shake.value * pi * 10) * 8 * (1 - _shake.value), 0),
        child: child,
      ),
      child: SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          fit: StackFit.expand,
          children: [
            CircularProgressIndicator(
              value: total.inMilliseconds == 0
                  ? 0
                  : (seconds * 1000 / total.inMilliseconds).clamp(0.0, 1.0),
              strokeWidth: 5,
              color: urgent || _hurried ? AppPalette.hurry : colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
            Center(
              child: Text(
                label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: urgent ? AppPalette.hurry : null,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Floats over the top bar, leaving the clock in sight, so it never covers
  /// the canvas or changes its size.
  Widget _hurryBanner(BuildContext context) {
    return Positioned.fill(
      // The clock and the padding around it.
      right: _limit == null ? 0 : 60,
      child: ValueListenableBuilder(
        valueListenable: _clock,
        builder: (context, _, _) => _hurryBannerFace(),
      ),
    );
  }

  Widget _hurryBannerFace() {
    return SizedBox.expand(
      child: IgnorePointer(
        child: AnimatedSlide(
          offset: _showBanner ? Offset.zero : const Offset(0, -0.3),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: _showBanner ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: _hurried ? _hurryMessage() : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  /// E.g. "Alex sent a hurry! -5s" or "Alex, Sam and 2 more sent hurries! -20s".
  static String _hurryText(List<String> by) {
    final cut = '-${(Hurries.cut * by.length).inSeconds}s';
    return switch (by) {
      [final one] => '$one sent a hurry! $cut',
      [final a, final b] => '$a and $b sent hurries! $cut',
      [final a, final b, final c] => '$a, $b and $c sent hurries! $cut',
      [final a, final b, ...final rest] => '$a, $b and ${rest.length} more sent hurries! $cut',
      _ => '',
    };
  }

  /// Who sent the hurries that just hit and the time they took away, and
  /// their messages below, one after another, e.g. "Robin: No pressure 😇".
  Widget _hurryMessage() {
    final messages = _bannerMessages;
    final shown = messages.isEmpty || _hitAt == null
        ? null
        : messages[min(
            messages.length - 1,
            _sinceHit.inMilliseconds ~/ _bannerTime.inMilliseconds,
          )];
    return Material(
      elevation: 4,
      color: AppPalette.hurry,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        // As high as the top bar: a long message shrinks a little to fit.
        child: LayoutBuilder(
          builder: (context, box) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SizedBox(width: box.maxWidth, child: _hurryLines(shown)),
          ),
        ),
      ),
    );
  }

  Widget _hurryLines(HurryPlan? shown) {
    return Row(
      children: [
        const Icon(Icons.bolt_rounded, color: Colors.white),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _hurryText([for (final h in _bannerHurries) h.by]),
                maxLines: shown == null ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              if (shown != null)
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: Text(
                    '${shown.by}: ${shown.message}',
                    key: ValueKey(shown),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, height: 1.2),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Covers the canvas until the player is ready to draw.
  Widget _readyCover(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: _ready,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 18),
                  textStyle: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 28),
                label: const Text('Ready'),
              ),
              const SizedBox(height: 12),
              Text(
                _limit == null ? 'Take your time.' : 'The clock starts when you press Ready.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _canvas() {
    return Center(
      child: CardboardCard(
        child: Stack(
          fit: StackFit.expand,
          children: [
            SketchPad(controller: _pad),
            if (!_started) _readyCover(context),
            IgnorePointer(
              ignoring: !_over,
              child: AnimatedOpacity(
                opacity: _over ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.35),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _stoppedEarly ? 'Done!' : "Time's up!",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (_retryOffer(context) case final retry?) ...[
                          const SizedBox(height: 12),
                          retry,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The colours on one row, the other tools and Done on the next, on a
  /// card of their own, so they read well on every day's scenery, in light
  /// and dark mode. On narrow screens the rows shrink a little rather than
  /// wrap.
  Widget _toolbar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (color: brush, :name, :key) in drawingColors)
                    InkResponse(
                      onTap: _pad.enabled ? () => _pad.setColor(brush) : null,
                      radius: 18,
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: _swatchTip(
                          withHotkey(name, key),
                          _swatch(colors, brush, size: 30, selected: _pad.color == brush),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (i, width) in brushWidths.indexed)
                          _widthButton(context, width, brushWidthKeys[i]),
                        _fillButton(context),
                        IconButton(
                          onPressed: _pad.enabled && _pad.canUndo ? _pad.undo : null,
                          tooltip: withCommandKey('Undo', 'Z'),
                          icon: const Icon(Icons.undo_rounded),
                        ),
                        IconButton(
                          onPressed: _pad.enabled && _pad.canRedo ? _pad.redo : null,
                          tooltip: withCommandKey('Redo', 'Y'),
                          icon: const Icon(Icons.redo_rounded),
                        ),
                        IconButton(
                          onPressed: _pad.enabled && !_pad.isEmpty ? _pad.clear : null,
                          tooltip: withHotkey('Clear', 'Delete'),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: _canSubmit ? _finish : null,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Done'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Once time is up, or Done stopped it early, before Done sends the
  /// drawing: draw it again for its price, while there are retries left;
  /// greyed out without the stars for it.
  Widget? _retryOffer(BuildContext context) {
    final retry = widget.retry;
    if (retry == null || !_over || _done || _saving) return null;
    final stars = retry.stars();
    if (stars == null) return null;
    final affordable = retry.starsOwned() >= stars;
    final price = '$stars ${stars == 1 ? 'star' : 'stars'}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.tonalIcon(
            onPressed: affordable ? () => _retry(stars) : null,
            icon: const Icon(Icons.replay_rounded),
            label: Text('Draw again · $stars ★'),
          ),
          const SizedBox(height: 6),
          Text(
            affordable ? 'Or press Done to send this one.' : 'Drawing again costs $price.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// Names a colour and its hotkey on a computer; phones have no tooltip.
  Widget _swatchTip(String message, Widget swatch) =>
      showsHotkeys ? Tooltip(message: message, child: swatch) : swatch;

  Widget _swatch(ColorScheme colors, Color brush, {required double size, required bool selected}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: brush,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.primary : colors.outline,
          width: selected ? 3 : 1,
        ),
      ),
      child: brush == AppPalette.eraser
          ? Icon(Icons.auto_fix_normal_rounded, size: size * 0.55, color: AppPalette.ink)
          : null,
    );
  }

  /// A brush width: a dot of that size, or a brush for the broad one that
  /// paints behind the lines, ringed when it's the one in use.
  Widget _widthButton(BuildContext context, double width, String key) {
    final colors = Theme.of(context).colorScheme;
    final selected = _pad.tool == SketchTool.brush && _pad.width == width;
    final broad = width >= Stroke.backgroundWidth;
    return _toolButton(
      context,
      tooltip: withHotkey(broad ? 'Broad brush' : 'Brush size', key),
      selected: selected,
      onTap: () => _pad.setWidth(width),
      child: Icon(
        broad ? Icons.brush_rounded : Icons.circle,
        size: broad ? 22 : 6 + width * 300,
        color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
      ),
    );
  }

  /// The bucket, ringed when it's in use.
  Widget _fillButton(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = _pad.tool == SketchTool.fill;
    return _toolButton(
      context,
      tooltip: withHotkey('Fill', 'F'),
      selected: selected,
      onTap: () => _pad.setTool(SketchTool.fill),
      child: Icon(
        Icons.format_color_fill_rounded,
        size: 22,
        color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
      ),
    );
  }

  Widget _toolButton(
    BuildContext context, {
    required String tooltip,
    required bool selected,
    required VoidCallback onTap,
    required Widget child,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InkResponse(
      onTap: _pad.enabled ? onTap : null,
      radius: 22,
      child: Tooltip(
        message: tooltip,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? colors.primaryContainer : null,
            border: Border.all(color: selected ? colors.primary : Colors.transparent, width: 2),
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}

/// Asks for a drawing's title once it's done, so typing it never takes
/// room from the canvas. Pops with the title, or null to keep drawing.
class _TitleDialog extends StatefulWidget {
  const _TitleDialog({required this.initial});

  final String initial;

  @override
  State<_TitleDialog> createState() => _TitleDialogState();
}

class _TitleDialogState extends State<_TitleDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = _controller.text.trim();
    void save() => Navigator.of(context).pop(title);
    return AlertDialog(
      title: const Text('Name your drawing'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: CharacterCard.maxTitleLength,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => title.isEmpty ? null : save(),
        decoration: const InputDecoration(
          labelText: 'Title',
          hintText: 'e.g. The early years',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Keep drawing')),
        FilledButton(onPressed: title.isEmpty ? null : save, child: const Text('Save')),
      ],
    );
  }
}

/// Over the whole screen while the drawing is saved: nothing else happens
/// until it's done.
class _Saving extends StatelessWidget {
  const _Saving();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black54,
      child: Center(
        child: Card(
          margin: const EdgeInsets.all(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    'Saving your drawing…',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
