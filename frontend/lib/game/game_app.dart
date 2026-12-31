import 'package:flutter/material.dart';

import '../platform/back_guard.dart';
import '../theme/app_theme.dart';
import 'game_session.dart';
import 'sound.dart';
import 'screens/daily_hub_screen.dart';
import 'screens/load_failed_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/server_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/sign_in_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/terms_screen.dart';
import 'screens/signup_screen.dart';
import 'widgets/above_navigation_bar.dart';
import 'widgets/game_action.dart';
import 'widgets/reload_on_new_day.dart';
import 'widgets/session_builder.dart';
import 'widgets/session_scope.dart';
import 'widgets/update_needed.dart';
import 'widgets/upright_on_phones.dart';
import 'widgets/key_controls.dart';

/// The game for a [GameSession], e.g. the offline mockup enabled through
/// `FeatureFlags.mockupGameplay`. On the web, the browser's back button
/// goes back one screen like the app's own, and on the first screen asks
/// "Leave the game?" ([BackGuard]). On a computer, Esc goes back the same
/// way, without leaving the game ([EscapeGoesBack]). On a phone held
/// sideways, it asks to turn the phone upright ([UprightOnPhones]). Once
/// the date has changed since it was loaded, it asks to reload
/// ([ReloadOnNewDay]). On Android, it stays above the navigation bar
/// ([AboveNavigationBar]), and asks to update an app that's too old
/// ([UpdateNeeded]).
class GameApp extends StatefulWidget {
  const GameApp({
    super.key,
    required this.session,
    this.splash = true,
    this.backGuard,
    this.reload,
  });

  final GameSession session;

  /// Whether the game opens on its title screen ([SplashScreen]).
  final bool splash;

  /// Catches the browser's back button, a [BackGuard] unless given.
  final BackGuard? backGuard;

  /// Reloads the app on a new day ([ReloadOnNewDay]); without it, nothing
  /// asks to.
  final VoidCallback? reload;

  @override
  State<GameApp> createState() => _GameAppState();
}

class _GameAppState extends State<GameApp> {
  final _navigator = GlobalKey<NavigatorState>();
  final _newDay = GlobalKey<ReloadOnNewDayState>();
  late final _backGuard = widget.backGuard ?? BackGuard();
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _backGuard.start(_onBack);
    sound
      ..preload()
      ..startMusic();
  }

  Future<void> _onBack() async {
    final navigator = _navigator.currentState;
    // While something is sent, its screen waits ([GameBusy]), and nothing
    // closes the popup of a new day ([ReloadOnNewDay]).
    if (navigator == null ||
        (_newDay.currentState?.asking ?? false) ||
        GameBusy.isBusy ||
        await navigator.maybePop() ||
        _asking ||
        !navigator.mounted) {
      return;
    }
    _asking = true;
    final leave = await showDialog<bool>(
      context: navigator.context,
      builder: (context) => AlertDialog(
        title: const Text('Leave the game?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Stay')),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    _asking = false;
    if (leave == true) _backGuard.leave();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: widget.session.isMockup ? 'Drawing Duel (Mockup)' : 'Drawing Duel',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      navigatorKey: _navigator,
      builder: (context, child) => SessionScope(
        session: widget.session,
        child: AboveNavigationBar(
          child: UprightOnPhones(
            child: UpdateNeeded(
              session: widget.session,
              child: ReloadOnNewDay(
                key: _newDay,
                reload: widget.reload,
                child: GameBusyBarrier(
                  child: EscapeGoesBack(navigator: _navigator, child: child!),
                ),
              ),
            ),
          ),
        ),
      ),
      home: GameRoot(session: widget.session, splash: widget.splash),
    );
  }
}

/// The screen for [session]'s phase, switched with a fade as it changes.
/// With [splash], the title screen comes first, while the game loads, until
/// it's tapped. The mockup also runs in one inside the real app
/// (`MockupShell`).
class GameRoot extends StatefulWidget {
  const GameRoot({super.key, required this.session, this.splash = false});

  final GameSession session;
  final bool splash;

  @override
  State<GameRoot> createState() => _GameRootState();
}

class _GameRootState extends State<GameRoot> {
  late bool _onSplash = widget.splash;

  GameSession get session => widget.session;

  /// The phase shown: the switch between screens only rebuilds when it
  /// changes, not on every change of the session.
  late GamePhase _phase = session.phase;

  @override
  void initState() {
    super.initState();
    session.addListener(_sessionChanged);
  }

  @override
  void didUpdateWidget(GameRoot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != session) {
      oldWidget.session.removeListener(_sessionChanged);
      session.addListener(_sessionChanged);
      _phase = session.phase;
    }
  }

  @override
  void dispose() {
    session.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (session.phase != _phase) setState(() => _phase = session.phase);
  }

  @override
  Widget build(BuildContext context) {
    // Its own, so a screen fading out never builds as the next phase's.
    final phase = _phase;
    return Builder(
      builder: (context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.96, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: _onSplash
            ? SplashScreen(
                key: const ValueKey('splash'),
                ready: phase != GamePhase.loading,
                onStart: () => setState(() => _onSplash = false),
              )
            : KeyedSubtree(
                key: ValueKey(phase),
                // The screen keeps up with the session on its own.
                child: SessionBuilder(
                  listenable: session,
                  live: () => session.phase == phase,
                  builder: (context) => _screenFor(phase),
                ),
              ),
      ),
    );
  }

  Widget _screenFor(GamePhase phase) => switch (phase) {
    GamePhase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
    GamePhase.loadFailed => LoadFailedScreen(controller: session),
    GamePhase.signIn => SignInScreen(controller: session),
    GamePhase.signup => SignupScreen(controller: session),
    GamePhase.terms => TermsScreen(controller: session),
    GamePhase.server => ServerScreen(controller: session),
    GamePhase.lobby => LobbyScreen(controller: session),
    GamePhase.setup => SetupScreen(controller: session),
    GamePhase.daily => DailyHubScreen(controller: session),
  };
}
