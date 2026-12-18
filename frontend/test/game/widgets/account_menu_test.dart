import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/game/widgets/account_menu.dart';

import '../../helpers.dart';

void main() {
  testWidgets('the account menu shows your Addict streak and your longest', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final game = await launchedGame(launchDate: firstMonday, day: 3);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [AccountMenu(session: game)]),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Addict streak: 3 days'), findsOneWidget);
    expect(find.text('Longest: 3 days. Starts over on Monday, 2 November 2026.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('not in speed mode', (tester) async {
    final game = await launchedGame(speed: true);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [AccountMenu(session: game)]),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Addict streak'), findsNothing);
  });
}
