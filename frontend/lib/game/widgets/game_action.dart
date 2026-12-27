import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../game_session.dart';

/// Runs a game action that sends something, and shows a snack bar if it
/// fails, instead of failing silently. Completes with whether the action
/// succeeded. While it's sent, the game is busy ([GameBusy]): a second
/// action is ignored (completes with `false`), the screen can't be left and
/// a barrier covers the app.
Future<bool> runGameAction(BuildContext context, Future<void> Function() action) async {
  final result = await runGameQuery<bool>(context, () async {
    await action();
    return true;
  }, sends: true);
  return result ?? false;
}

/// [runGameAction] for a step of the day, sent from a screen made for it: if
/// that day turns out to be over, what the screen shows is too, so it closes.
Future<bool> runDayAction(BuildContext context, Future<void> Function() action) async {
  var over = false;
  final done = await runGameAction(context, () async {
    try {
      await action();
    } on DayOver {
      over = true;
      rethrow;
    }
  });
  if (over && context.mounted) Navigator.of(context).pop();
  return done;
}

/// Like [runGameAction] for actions with a result; completes with `null` if
/// the action failed. Loading something leaves the game usable; with
/// [sends], it's held busy like [runGameAction], and completes with `null`
/// at once if something else is being sent.
Future<T?> runGameQuery<T>(
  BuildContext context,
  Future<T> Function() action, {
  bool sends = false,
}) async {
  if (sends && GameBusy.isBusy) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final release = sends ? GameBusy._hold(context) : null;
  try {
    return await action();
  } catch (error) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        error is SignInRejected
            // Errors never sign you out, but a rejected sign-in may need it.
            ? SnackBar(
                content: Text(
                  'That didn\'t work: $error If it keeps happening, sign out and sign in again.',
                ),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 10),
                action: SnackBarAction(
                  label: 'Sign out',
                  onPressed: () => error.signOut().ignore(),
                ),
              )
            : SnackBar(
                content: Text('That didn\'t work: $error'),
                behavior: SnackBarBehavior.floating,
              ),
      );
    return null;
  } finally {
    release?.call();
  }
}

/// Whether the game is sending something ([runGameAction]). While it is,
/// [GameBusyBarrier] covers the app, and the screen that sent it can't be
/// left: its back button, Android's back, the browser's back and Esc wait.
abstract final class GameBusy {
  static final _sending = ValueNotifier<int>(0);

  /// The number of actions being sent, for [GameBusyBarrier].
  static ValueListenable<int> get sending => _sending;

  static bool get isBusy => _sending.value > 0;

  /// Holds the game busy, and the route of [context] from being popped,
  /// until the returned function is called.
  static VoidCallback _hold(BuildContext context) {
    final route = context.mounted ? ModalRoute.of(context) : null;
    final entry = _BusyPopEntry();
    route?.registerPopEntry(entry);
    _sending.value++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _sending.value--;
      route?.unregisterPopEntry(entry);
      entry.dispose();
    };
  }
}

class _BusyPopEntry extends PopEntry<Object?> {
  final _canPop = ValueNotifier(false);

  @override
  ValueListenable<bool> get canPopNotifier => _canPop;

  void dispose() => _canPop.dispose();
}

/// Covers the app with a light barrier while it sends something
/// ([GameBusy]), so nothing else can be tapped. After [stillAfter], it says
/// "Still sending…", so a slow request doesn't look frozen.
class GameBusyBarrier extends StatefulWidget {
  const GameBusyBarrier({
    super.key,
    required this.child,
    this.stillAfter = const Duration(seconds: 10),
  });

  final Widget child;
  final Duration stillAfter;

  @override
  State<GameBusyBarrier> createState() => _GameBusyBarrierState();
}

class _GameBusyBarrierState extends State<GameBusyBarrier> {
  Timer? _tintTimer;
  Timer? _stillTimer;
  bool _tinted = false;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    GameBusy.sending.addListener(_changed);
  }

  @override
  void dispose() {
    GameBusy.sending.removeListener(_changed);
    _tintTimer?.cancel();
    _stillTimer?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!GameBusy.isBusy) {
      _tintTimer?.cancel();
      _stillTimer?.cancel();
      _tintTimer = _stillTimer = null;
      _tinted = _still = false;
    } else {
      // Quick requests only block taps; the tint comes once one takes a
      // moment, so it doesn't flash.
      _tintTimer ??= Timer(const Duration(milliseconds: 300), () => setState(() => _tinted = true));
      _stillTimer ??= Timer(widget.stillAfter, () => setState(() => _still = true));
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (GameBusy.isBusy)
          Positioned.fill(
            child: Semantics(
              label: 'Sending',
              liveRegion: true,
              child: AbsorbPointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  color: Colors.black.withValues(alpha: _tinted ? 0.12 : 0),
                  child: _still ? const Center(child: _StillSending()) : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _StillSending extends StatelessWidget {
  const _StillSending();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      elevation: 3,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 12),
            Text('Still sending…', style: Theme.of(context).textTheme.bodyLarge),
          ],
        ),
      ),
    );
  }
}

/// The kinds of Material button a [BusyButton] can be.
enum BusyButtonKind { filled, tonal, outlined, text }

/// A button whose [onPressed] sends something: while the future it returns
/// runs, its label is replaced by a small spinner of the same size, in the
/// label's color, and it can't be tapped again.
class BusyButton extends StatefulWidget {
  const BusyButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.kind = BusyButtonKind.filled,
    this.style,
  });

  const BusyButton.tonal({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.style,
  }) : kind = BusyButtonKind.tonal;

  const BusyButton.outlined({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.style,
  }) : kind = BusyButtonKind.outlined;

  const BusyButton.text({
    super.key,
    required this.onPressed,
    required this.child,
    this.icon,
    this.style,
  }) : kind = BusyButtonKind.text;

  /// Null greys the button out.
  final FutureOr<void> Function()? onPressed;
  final Widget child;
  final Widget? icon;
  final BusyButtonKind kind;
  final ButtonStyle? style;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    final result = widget.onPressed!();
    if (result is! Future) return;
    setState(() => _busy = true);
    try {
      await result;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed == null
        ? null
        : _busy
        // Disabled-looking would flash grey; it ignores taps instead.
        ? () {}
        : _press;
    final child = _busy
        ? Stack(
            alignment: Alignment.center,
            children: [
              Opacity(opacity: 0, child: widget.child),
              const _ButtonSpinner(),
            ],
          )
        : widget.child;
    final icon = widget.icon == null ? null : Opacity(opacity: _busy ? 0 : 1, child: widget.icon);
    return Semantics(
      label: _busy ? 'Sending' : null,
      child: switch (widget.kind) {
        BusyButtonKind.filled =>
          icon == null
              ? FilledButton(onPressed: onPressed, style: widget.style, child: child)
              : FilledButton.icon(
                  onPressed: onPressed,
                  style: widget.style,
                  icon: icon,
                  label: child,
                ),
        BusyButtonKind.tonal =>
          icon == null
              ? FilledButton.tonal(onPressed: onPressed, style: widget.style, child: child)
              : FilledButton.tonalIcon(
                  onPressed: onPressed,
                  style: widget.style,
                  icon: icon,
                  label: child,
                ),
        BusyButtonKind.outlined =>
          icon == null
              ? OutlinedButton(onPressed: onPressed, style: widget.style, child: child)
              : OutlinedButton.icon(
                  onPressed: onPressed,
                  style: widget.style,
                  icon: icon,
                  label: child,
                ),
        BusyButtonKind.text =>
          icon == null
              ? TextButton(onPressed: onPressed, style: widget.style, child: child)
              : TextButton.icon(
                  onPressed: onPressed,
                  style: widget.style,
                  icon: icon,
                  label: child,
                ),
      },
    );
  }
}

/// The spinner in a busy [BusyButton], in the color of the button's label:
/// the button stays enabled, so the theme's primary would be invisible on a
/// filled button.
class _ButtonSpinner extends StatelessWidget {
  const _ButtonSpinner();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(
      strokeWidth: 2.5,
      color: DefaultTextStyle.of(context).style.color,
    ),
  );
}
