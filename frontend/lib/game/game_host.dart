import 'package:flutter/material.dart';

import '../platform/page_reload.dart';
import 'game_app.dart';
import 'game_session.dart';

/// Runs the game, and starts it over when it asks to be reloaded on a new
/// day: by reloading the page on the web, elsewhere with a new session and
/// new screens, as if the app had just been opened.
class GameHost extends StatefulWidget {
  const GameHost({super.key, required this.newSession, this.splash = true});

  final GameSession Function() newSession;

  /// See [GameApp.splash].
  final bool splash;

  @override
  State<GameHost> createState() => _GameHostState();
}

class _GameHostState extends State<GameHost> {
  late GameSession _session = widget.newSession();

  // The old session isn't disposed: an answer may still be on its way to it.
  void _restart() => setState(() => _session = widget.newSession());

  @override
  Widget build(BuildContext context) => GameApp(
    key: ObjectKey(_session),
    session: _session,
    splash: widget.splash,
    reload: canReloadPage ? reloadPage : _restart,
  );
}
