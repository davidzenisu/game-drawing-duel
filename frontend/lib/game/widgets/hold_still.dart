import 'package:flutter/widgets.dart';

/// Holds [child] still while [still]: its animations pause and it shows as
/// one picture, so whatever moves in front of it, like a sheet scrolling
/// over it, is all that costs a frame.
class HoldStill extends StatefulWidget {
  const HoldStill({super.key, required this.still, required this.child});

  final bool still;
  final Widget child;

  @override
  State<HoldStill> createState() => _HoldStillState();
}

class _HoldStillState extends State<HoldStill> {
  late final _snapshot = SnapshotController(allowSnapshotting: widget.still);

  @override
  void didUpdateWidget(HoldStill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _snapshot.allowSnapshotting = widget.still;
  }

  @override
  void dispose() {
    _snapshot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _snapshot,
    child: TickerMode(enabled: !widget.still, child: widget.child),
  );
}
