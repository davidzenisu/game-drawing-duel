import 'package:flutter/material.dart';

import '../game_session.dart';
import '../rules/themes.dart';
import '../widgets/game_action.dart';
import '../widgets/terms.dart';
import '../widgets/themed_background.dart';

/// Account creation: sign up and pick a first name.
class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key, required this.controller});

  final GameSession controller;

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final _name = TextEditingController();

  /// The mockup has no account to accept anything for.
  late bool _termsAccepted = widget.controller.isMockup;

  @override
  void initState() {
    super.initState();
    _name.text = widget.controller.suggestedFirstName;
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _useSocialProfile() {
    // Stands in for the first name a social login would provide.
    _name.text = 'Alex';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final canContinue = _name.text.trim().isNotEmpty && _termsAccepted;
    return Scaffold(
      body: ThemedBackground(
        theme: DailyTheme.forest,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.brush_rounded,
                        size: 48,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Drawing Duel',
                        style: textTheme.headlineMedium,
                        textAlign: TextAlign.center,
                      ),
                      if (widget.controller.isMockup) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Mockup mode: nothing is saved, the other players are simulated.',
                          style: textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (widget.controller.isMockup) ...[
                        OutlinedButton.icon(
                          onPressed: _useSocialProfile,
                          icon: const Icon(Icons.account_circle_outlined),
                          label: const Text('Sign up with social login'),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'First name',
                          helperText: 'This is how your friends will see you.',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => canContinue
                            ? runGameAction(context, () => widget.controller.signUp(_name.text))
                            : null,
                      ),
                      if (!widget.controller.isMockup) ...[
                        const SizedBox(height: 16),
                        AcceptTerms(
                          accepted: _termsAccepted,
                          onChanged: (accepted) => setState(() => _termsAccepted = accepted),
                        ),
                      ],
                      const SizedBox(height: 24),
                      BusyButton(
                        onPressed: canContinue
                            ? () =>
                                  runGameAction(context, () => widget.controller.signUp(_name.text))
                            : null,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        child: const Text('Finish account'),
                      ),
                      if (widget.controller.isMockup) ...[
                        const SizedBox(height: 8),
                        BusyButton.outlined(
                          onPressed: canContinue
                              ? () => runGameAction(
                                  context,
                                  () => widget.controller.startOnDayEight(_name.text),
                                )
                              : null,
                          icon: const Icon(Icons.fast_forward_rounded),
                          child: const Text('Start on day 8'),
                        ),
                        const SizedBox(height: 8),
                        BusyButton.outlined(
                          onPressed: canContinue
                              ? () => runGameAction(
                                  context,
                                  () => widget.controller.startOnDayFifteen(_name.text),
                                )
                              : null,
                          icon: const Icon(Icons.fast_forward_rounded),
                          child: const Text('Start on day 15'),
                        ),
                        const SizedBox(height: 8),
                        BusyButton.outlined(
                          onPressed: canContinue
                              ? () => runGameAction(
                                  context,
                                  () => widget.controller.startOnDayTwentyTwo(_name.text),
                                )
                              : null,
                          icon: const Icon(Icons.fast_forward_rounded),
                          child: const Text('Start on day 22'),
                        ),
                        const SizedBox(height: 8),
                        BusyButton.outlined(
                          onPressed: canContinue
                              ? () => runGameAction(
                                  context,
                                  () => widget.controller.startOnSeasonTwo(_name.text),
                                )
                              : null,
                          icon: const Icon(Icons.fast_forward_rounded),
                          child: const Text('Start on season 2'),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Skips ahead: a regular server with 5 simulated friends, its first weeks already played. '
                          'Day 15 has the first Arena decided and the first campaign world; day 22 the Trading '
                          'Post open with the first week\'s cards; season 2 on day 50, week 7, with its new themes.',
                          style: textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (!widget.controller.isMockup) ...[
                        const SizedBox(height: 8),
                        BusyButton.text(
                          onPressed: () => runGameAction(context, widget.controller.signOut),
                          child: const Text('Use a different account'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
