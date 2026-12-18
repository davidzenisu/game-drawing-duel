import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_app.dart';
import 'package:frontend/game/widgets/game_action.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../back_guard_test.dart' show FakeBackGuard;

/// A slow server: each request waits until [finish] answers it.
class SlowServer {
  int sent = 0;
  final _pending = <Completer<void>>[];

  Future<void> send() {
    sent++;
    final request = Completer<void>();
    _pending.add(request);
    return request.future;
  }

  void finish() => _pending.removeAt(0).complete();
}

void main() {
  late SlowServer server;
  setUp(() => server = SlowServer());

  /// A screen opened over a home screen, with a [BusyButton] sending to
  /// [server] and a plain button that would send too.
  Future<void> openSendScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => GameBusyBarrier(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                    appBar: AppBar(title: const Text('Send')),
                    body: Column(
                      children: [
                        BusyButton(
                          onPressed: () => runGameAction(context, server.send),
                          child: const Text('Submit'),
                        ),
                        OutlinedButton(
                          onPressed: () => runGameAction(context, server.send),
                          child: const Text('Not migrated'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Finder spinner() => find.byType(CircularProgressIndicator);

  testWidgets('a busy button spins while it sends, and sends once however often it is tapped', (
    tester,
  ) async {
    await openSendScreen(tester);

    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(spinner(), findsOneWidget);
    // Taps go nowhere: the button ignores them, the barrier catches the rest.
    await tester.tap(find.text('Submit'), warnIfMissed: false);
    await tester.tap(find.text('Not migrated'), warnIfMissed: false);
    await tester.pump();
    expect(server.sent, 1);

    server.finish();
    await tester.pumpAndSettle();
    expect(spinner(), findsNothing);
    expect(GameBusy.isBusy, isFalse);
    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(server.sent, 2);
    server.finish();
    await tester.pumpAndSettle();
  });

  testWidgets('a busy button\'s spinner has the color of its label, so it shows on the button', (
    tester,
  ) async {
    final buttons = {
      'Filled': (Future<void> Function() send) =>
          BusyButton(onPressed: send, child: const Text('Filled')),
      'Tonal': (Future<void> Function() send) =>
          BusyButton.tonal(onPressed: send, child: const Text('Tonal')),
      'Outlined': (Future<void> Function() send) =>
          BusyButton.outlined(onPressed: send, child: const Text('Outlined')),
      'Text': (Future<void> Function() send) =>
          BusyButton.text(onPressed: send, child: const Text('Text')),
      'Icon': (Future<void> Function() send) =>
          BusyButton(onPressed: send, icon: const Icon(Icons.send), child: const Text('Icon')),
    };
    for (final MapEntry(key: label, value: button) in buttons.entries) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
          home: Scaffold(body: Center(child: button(server.send))),
        ),
      );
      final labelColor = DefaultTextStyle.of(tester.element(find.text(label))).style.color;
      await tester.tap(find.text(label));
      await tester.pump();
      final indicator = tester.widget<CircularProgressIndicator>(spinner());
      expect(indicator.color, labelColor, reason: label);
      if (label == 'Filled') {
        // A filled button is primary: a primary spinner wouldn't show.
        expect(indicator.color, isNot(Theme.of(tester.element(spinner())).colorScheme.primary));
      }
      server.finish();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a second action is ignored while one is sent, even without a busy button', (
    tester,
  ) async {
    await openSendScreen(tester);
    final context = tester.element(find.text('Not migrated'));

    final first = runGameAction(context, server.send);
    expect(await runGameAction(context, server.send), isFalse);
    expect(await runGameQuery(context, () async => 1, sends: true), isNull);
    // Loading something isn't held back.
    expect(await runGameQuery(context, () async => 1), 1);
    expect(server.sent, 1);

    server.finish();
    expect(await first, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('the screen can\'t be left while it sends, and can after', (tester) async {
    await openSendScreen(tester);

    await tester.tap(find.text('Submit'));
    await tester.pump();
    await tester.binding.handlePopRoute(); // Android's back
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Submit'), findsOneWidget);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(await navigator.maybePop(), isTrue); // app bar's back: held
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Submit'), findsOneWidget);

    server.finish();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Submit'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a slow request says it\'s still sending', (tester) async {
    await openSendScreen(tester);

    await tester.tap(find.text('Submit'));
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Still sending…'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Still sending…'), findsOneWidget);

    server.finish();
    await tester.pumpAndSettle();
    expect(find.text('Still sending…'), findsNothing);
  });

  testWidgets('the browser\'s back waits too, without asking to leave', (tester) async {
    final guard = FakeBackGuard();
    await tester.pumpWidget(
      GameApp(session: MockGameSession(seed: 1), splash: false, backGuard: guard),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: BusyButton(
            onPressed: () => runGameAction(context, server.send),
            child: const Text('Submit'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Submit'));
    await tester.pump();
    guard.back();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Submit'), findsOneWidget);
    expect(find.text('Leave the game?'), findsNothing);

    server.finish();
    await tester.pumpAndSettle();
    guard.back();
    await tester.pumpAndSettle();
    expect(find.text('Submit'), findsNothing);
  });
}
