import 'package:flutter/widgets.dart';

/// Builds with [builder] again whenever [listenable] (the game session)
/// changes, like [ListenableBuilder], except while its screen is hidden
/// under another one: a screen under the arena doesn't rebuild for every
/// vote there. It catches up once it shows again.
///
/// A screen is hidden under an opaque route, which turns its tickers off
/// ([TickerMode]); under a dialog it stays in sight, and keeps up.
class SessionBuilder extends StatefulWidget {
  const SessionBuilder({super.key, required this.listenable, required this.builder, this.live});

  final Listenable listenable;
  final WidgetBuilder builder;

  /// Whether changes still concern it; it stops following them once this
  /// says no, e.g. a screen fading out for the next phase's, whose data is
  /// gone.
  final bool Function()? live;

  @override
  State<SessionBuilder> createState() => _SessionBuilderState();
}

class _SessionBuilderState extends State<SessionBuilder> {
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(SessionBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Showing again builds anyway, its dependencies changed: whatever
    // changed while hidden shows then.
    _shown = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (_shown && (widget.live?.call() ?? true)) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
