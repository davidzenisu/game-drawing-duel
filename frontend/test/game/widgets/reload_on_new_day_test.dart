import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/game_app.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/screens/drawing_screen.dart';
import 'package:frontend/game/widgets/game_action.dart';
import 'package:frontend/game/widgets/reload_on_new_day.dart';
import 'package:frontend/mockup/mock_game_session.dart';

import '../back_guard_test.dart' show FakeBackGuard;

void main() {
  late DateTime now;
  late int reloads;
  final navigator = GlobalKey<NavigatorState>();
  final popup = find.text('A new day has started');

  setUp(() {
    now = DateTime.utc(2026, 12, 28, 20);
    reloads = 0;
  });

  Future<void> open(WidgetTester tester, {bool available = true}) => tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      builder: (_, child) => ReloadOnNewDay(
        now: () => now,
        reload: available ? () => reloads++ : null,
        child: GameBusyBarrier(child: child!),
      ),
      home: const Scaffold(body: Text('Hub')),
    ),
  );

  Future<void> reopen(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump();
  }

  testWidgets('reopened on the same date (UTC): no popup', (tester) async {
    await open(tester);
    now = DateTime.utc(2026, 12, 28, 23, 59, 59);
    await reopen(tester);
    expect(popup, findsNothing);
  });

  testWidgets('reopened on another date: one popup, only OK closes it, by reloading', (
    tester,
  ) async {
    await open(tester);
    now = DateTime.utc(2026, 12, 29, 0, 0, 1);
    await reopen(tester);
    await reopen(tester);
    expect(popup, findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
    expect(reloads, 0);

    await tester.tap(find.text('OK'));
    expect(reloads, 1);
  });

  testWidgets('where the app can\'t be reloaded, no popup, which nothing could close', (
    tester,
  ) async {
    await open(tester, available: false);
    now = DateTime.utc(2026, 12, 29, 0, 0, 1);
    await reopen(tester);
    await tester.pump(const Duration(days: 1));
    expect(popup, findsNothing);
  });

  testWidgets('Enter presses OK', (tester) async {
    await open(tester);
    now = DateTime.utc(2026, 12, 29, 9);
    await reopen(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(reloads, 1);
  });

  testWidgets('left on screen, the popup comes at midnight UTC', (tester) async {
    final start = clock.now();
    final opened = now;
    await tester.pumpWidget(
      MaterialApp(
        home: ReloadOnNewDay(
          reload: () => reloads++,
          now: () => opened.add(clock.now().difference(start)),
          child: const Text('Hub'),
        ),
      ),
    );
    await tester.pump(const Duration(hours: 3, minutes: 59, seconds: 59));
    expect(popup, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(popup, findsOneWidget);
  });

  testWidgets('a timer that fires early waits for the rest', (tester) async {
    await open(tester);
    now = DateTime.utc(2026, 12, 28, 23, 59, 58);
    await tester.pump(const Duration(hours: 4));
    expect(popup, findsNothing);
    now = DateTime.utc(2026, 12, 29);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(popup, findsOneWidget);
  });

  testWidgets('waits until the drawing screen is closed', (tester) async {
    await open(tester);
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const DrawingScreen(
          subject: 'Sam',
          prompt: '"Sauna Lord"',
          hint: 'A challenger prompt',
          rarity: Rarity.hero,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    now = DateTime.utc(2026, 12, 29, 0, 1);
    await reopen(tester);
    expect(find.byType(DrawingScreen), findsOneWidget);
    expect(popup, findsNothing);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(DrawingScreen), findsNothing);
    expect(popup, findsOneWidget);
  });

  testWidgets('waits until everything is sent', (tester) async {
    await open(tester);
    final sent = Completer<void>();
    final action = runGameAction(tester.element(find.text('Hub')), () => sent.future);
    now = DateTime.utc(2026, 12, 29, 0, 1);
    await reopen(tester);
    expect(popup, findsNothing);

    sent.complete();
    await action;
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
  });

  testWidgets("in the game, the browser's back and Esc leave the popup and what's under it", (
    tester,
  ) async {
    final guard = FakeBackGuard();
    await tester.pumpWidget(
      GameApp(
        session: MockGameSession(seed: 1),
        splash: false,
        backGuard: guard,
        reload: () => reloads++,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Menu'))));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);

    guard.back();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(popup, findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('Leave the game?'), findsNothing);
  });
}
