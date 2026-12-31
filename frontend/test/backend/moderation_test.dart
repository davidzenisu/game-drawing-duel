import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/api_client.dart';
import 'package:frontend/backend/api_game_session.dart';
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/game/widgets/account_menu.dart';

import 'fakes.dart';

/// Lets everything asked in the background arrive.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  late ApiGameSession alex;

  /// Alex's server, which only Sam joined.
  Future<void> open() async {
    final backend = FakeBackend();
    Future<ApiGameSession> signedUp(String token, String name) async {
      final session = ApiGameSession(
        api: ApiClient(
          baseUrl: 'https://api.example',
          auth: FakeAuthClient(token: token, profile: const AuthProfile()),
          httpClient: backend.client,
        ),
      );
      await session.start();
      await session.signUp(name);
      return session;
    }

    alex = await signedUp('alex', 'Alex');
    await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
    final sam = await signedUp('sam', 'Sam');
    final preview = await sam.previewServer(alex.server.code);
    await sam.joinServer(preview, preview.players[1]);
    await alex.refreshServer();
  }

  test('blocks a player and shows them again', () async {
    await open();
    final sam = alex.server.players[1];
    await alex.setBlocked(sam, blocked: true);
    expect(alex.moderation.blocked, {sam.id});
    await alex.setBlocked(sam, blocked: false);
    expect(alex.moderation.blocked, isEmpty);
  });

  testWidgets('blocking from the account menu, once confirmed', (tester) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(open);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [AccountMenu(session: alex)]),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Account'));
    await _settle(tester);
    await tester.tap(find.text('Block players'));
    await _settle(tester);
    expect(find.text('Block'), findsOneWidget, reason: 'only Sam joined');
    await tester.tap(find.text('Block'));
    await _settle(tester);
    expect(find.text('Block Sam?'), findsOneWidget);
    expect(alex.moderation.blocked, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Block'));
    await _settle(tester);
    expect(find.text('Blocked'), findsOneWidget);
    await tester.tap(find.text('Unblock'));
    await _settle(tester);
    expect(find.text('Blocked'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

/// Lets the fake backend's answers arrive and shows them.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(settle);
  }
  await tester.pump(const Duration(milliseconds: 400));
}
