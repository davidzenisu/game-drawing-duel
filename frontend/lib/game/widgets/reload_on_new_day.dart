import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../../platform/page_reload.dart';
import '../screens/drawing_screen.dart';
import 'game_action.dart';

/// Tells the player that the app will be reloaded once the date (UTC, as the
/// game's days) isn't the one it was loaded on any more, and reloads it on
/// OK: an app left open would keep showing the day before, and an old
/// version of itself.
///
/// It compares the dates when the app is shown again or gets the focus, and
/// once at midnight UTC for an app left on screen, with a single timer. The
/// popup waits while a drawing is open or something is being sent.
///
/// It sits above the app's navigator, e.g. in `MaterialApp.builder`: the
/// popup is no route, so nothing can close it or open on top of it.
///
/// Without [reload], nothing asks: OK could do nothing, and the popup would
/// stay for good.
class ReloadOnNewDay extends StatefulWidget {
  const ReloadOnNewDay({super.key, required this.child, required this.reload, this.now});

  final Widget child;

  /// Starts the app over, which takes this widget with it.
  final VoidCallback? reload;

  /// The time now, from `clock` unless given.
  final DateTime Function()? now;

  @override
  State<ReloadOnNewDay> createState() => ReloadOnNewDayState();
}

class ReloadOnNewDayState extends State<ReloadOnNewDay> {
  late final DateTime _loadedOn = _today;
  AppLifecycleListener? _lifecycle;
  Timer? _midnight;

  /// Whether the date changed since the app was loaded.
  bool _newDay = false;

  /// Whether the popup covers the app. Once it does, it stays.
  bool get asking => _asking;
  bool _asking = false;

  DateTime get _now => (widget.now ?? clock.now)().toUtc();

  DateTime get _today => DateUtils.dateOnly(_now);

  @override
  void initState() {
    super.initState();
    if (widget.reload == null) return;
    _loadedOn;
    _lifecycle = AppLifecycleListener(onShow: _check, onResume: _check);
    GameBusy.sending.addListener(_heldBackChanged);
    DrawingScreen.open.addListener(_heldBackChanged);
    _waitForMidnight();
  }

  @override
  void dispose() {
    _midnight?.cancel();
    _lifecycle?.dispose();
    GameBusy.sending.removeListener(_heldBackChanged);
    DrawingScreen.open.removeListener(_heldBackChanged);
    super.dispose();
  }

  void _waitForMidnight() {
    final now = _now;
    final midnight = DateTime.utc(now.year, now.month, now.day + 1);
    _midnight = Timer(midnight.difference(now), () {
      _check();
      // Fired a little early: wait for the rest.
      if (!_newDay) _waitForMidnight();
    });
  }

  void _check() {
    if (_newDay || _today == _loadedOn) return;
    _newDay = true;
    _midnight?.cancel();
    _ask();
  }

  /// Screens open and close while the app builds: ask after that.
  void _heldBackChanged() {
    if (!_newDay) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _ask())
      ..ensureVisualUpdate();
  }

  void _ask() {
    if (!mounted || _asking || GameBusy.isBusy || DrawingScreen.open.value > 0) return;
    setState(() => _asking = true);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Out of reach of taps, keys and screen readers while covered.
        ExcludeFocus(
          excluding: _asking,
          child: IgnorePointer(
            ignoring: _asking,
            child: ExcludeSemantics(excluding: _asking, child: widget.child),
          ),
        ),
        if (_asking) ...[
          const ModalBarrier(dismissible: false, color: Colors.black54),
          FocusScope(
            autofocus: true,
            child: AlertDialog(
              title: const Text('A new day has started'),
              content: const Text(
                // Only the page's reload also brings the app's current version.
                canReloadPage
                    ? 'The app has changed since you last opened it and will be reloaded.'
                    : 'The game will be loaded again.',
              ),
              actions: [
                FilledButton(autofocus: true, onPressed: widget.reload, child: const Text('OK')),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
