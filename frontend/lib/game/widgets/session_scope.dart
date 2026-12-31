import 'package:flutter/widgets.dart';

import '../game_session.dart';

/// Hands the [session] to widgets deep in screens that don't take it, e.g.
/// a drawing's report button.
class SessionScope extends InheritedWidget {
  const SessionScope({super.key, required this.session, required super.child});

  final GameSession session;

  static GameSession? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SessionScope>()?.session;

  @override
  bool updateShouldNotify(SessionScope oldWidget) => session != oldWidget.session;
}
