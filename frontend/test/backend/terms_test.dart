import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/api_client.dart';
import 'package:frontend/backend/api_game_session.dart';
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/screens/signup_screen.dart';
import 'package:frontend/game/screens/terms_screen.dart';

import 'fakes.dart';

void main() {
  late FakeBackend backend;
  late ApiGameSession session;

  setUp(() {
    backend = FakeBackend()..termsPending.add('alex');
    session = ApiGameSession(
      api: ApiClient(
        baseUrl: 'https://api.example',
        auth: FakeAuthClient(token: 'alex', profile: const AuthProfile()),
        httpClient: backend.client,
      ),
    );
  });

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: screen));
  }

  Future<void> tapAndLoad(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('signing up needs the terms accepted', (tester) async {
    await tester.runAsync(session.start);
    expect(session.phase, GamePhase.signup);
    await show(tester, SignupScreen(controller: session));
    await tester.enterText(find.byType(TextField), 'Alex');
    await tester.pump();
    await tapAndLoad(tester, 'Finish account');
    expect(session.phase, GamePhase.signup);
    expect(backend.players, isEmpty);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tapAndLoad(tester, 'Finish account');
    expect(session.phase, GamePhase.server);
    expect(backend.termsPending, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('players with an account are asked once', (tester) async {
    backend.players['alex'] = {'id': 'player-uuid-1', 'first_name': 'Alex'};
    await tester.runAsync(session.start);
    expect(session.phase, GamePhase.terms);
    await show(tester, TermsScreen(controller: session));
    await tapAndLoad(tester, 'Go on playing');
    expect(session.phase, GamePhase.terms, reason: 'not ticked yet');

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tapAndLoad(tester, 'Go on playing');
    expect(session.phase, GamePhase.server);
    expect(session.accountName, 'Alex');
    expect(tester.takeException(), isNull);

    await tester.runAsync(session.start);
    expect(session.phase, GamePhase.server);
  });
}
