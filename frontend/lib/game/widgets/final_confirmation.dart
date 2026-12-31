import 'dart:async';

import 'package:flutter/material.dart';

/// The last question before something that can't be undone; confirming only
/// unlocks after [countdownSeconds]. Pops whether it was confirmed.
class FinalConfirmation extends StatefulWidget {
  const FinalConfirmation({
    super.key,
    required this.text,
    required this.confirm,
    required this.cancel,
  });

  final String text;

  /// The labels of the buttons.
  final String confirm;
  final String cancel;

  /// Seconds to wait before it can be confirmed.
  static const countdownSeconds = 10;

  @override
  State<FinalConfirmation> createState() => _FinalConfirmationState();
}

class _FinalConfirmationState extends State<FinalConfirmation> {
  int _secondsLeft = FinalConfirmation.countdownSeconds;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _secondsLeft--);
      if (_secondsLeft == 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: const Icon(Icons.warning_amber_rounded),
    title: const Text('Are you sure?'),
    content: Text(widget.text),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.cancel)),
      FilledButton(
        onPressed: _secondsLeft > 0 ? null : () => Navigator.pop(context, true),
        style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
        child: Text(_secondsLeft > 0 ? '${widget.confirm} ($_secondsLeft)' : widget.confirm),
      ),
    ],
  );
}
