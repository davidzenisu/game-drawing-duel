import 'package:flutter/material.dart';

import '../tutorials.dart';
import '../widgets/tutorial_dialog.dart';

/// Every intro, to see again any time, but the [hidden] ones (of what
/// this account doesn't see, like the Trading Post while it's tried out).
class HowToPlayScreen extends StatelessWidget {
  const HowToPlayScreen({super.key, this.hidden = const {}});

  final Set<Tutorial> hidden;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('How to play')),
      body: ListView(
        children: [
          for (final tutorial in Tutorial.values)
            if (!hidden.contains(tutorial))
              ListTile(
                leading: Icon(tutorial.icon),
                title: Text(tutorial.title),
                subtitle: Text(tutorial.pages.first.title),
                trailing: const Icon(Icons.play_circle_outline_rounded),
                onTap: () => showTutorial(context, tutorial),
              ),
        ],
      ),
    );
  }
}
