import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/session_builder.dart';

void main() {
  testWidgets('a screen hidden under another one waits to show again before rebuilding', (
    tester,
  ) async {
    final session = ValueNotifier(0);
    addTearDown(session.dispose);
    var builds = 0;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: SessionBuilder(
          listenable: session,
          builder: (context) {
            builds++;
            return Text('votes ${session.value}');
          },
        ),
      ),
    );
    expect(builds, 1);

    session.value++;
    await tester.pump();
    expect(builds, 2, reason: 'in sight, it keeps up');

    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (context) => const Text('arena')),
    );
    await tester.pumpAndSettle();
    final hidden = builds;
    for (var vote = 0; vote < 5; vote++) {
      session.value++;
      await tester.pump();
    }
    expect(builds, hidden, reason: 'no rebuild for every vote while hidden');

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('votes 6'), findsOneWidget, reason: 'it catches up once it shows again');

    showDialog<void>(
      context: navigator.currentContext!,
      builder: (context) => const Text('dialog'),
    );
    await tester.pumpAndSettle();
    final underDialog = builds;
    session.value++;
    await tester.pump();
    expect(builds, underDialog + 1, reason: 'under a dialog it stays in sight');
  });

  testWidgets('it stops following changes once they no longer concern it', (tester) async {
    final session = ValueNotifier(0);
    addTearDown(session.dispose);
    var builds = 0;
    var live = true;
    await tester.pumpWidget(
      SessionBuilder(
        listenable: session,
        live: () => live,
        builder: (context) {
          builds++;
          return const SizedBox();
        },
      ),
    );
    live = false;
    session.value++;
    await tester.pump();
    expect(builds, 1);
  });
}
