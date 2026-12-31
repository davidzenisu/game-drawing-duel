import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/api_client.dart';
import 'package:frontend/backend/api_game_session.dart';
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/moderation.dart';
import 'package:frontend/game/screens/moderation_screen.dart';
import 'package:frontend/game/screens/ranking_detail_screen.dart';
import 'package:frontend/game/screens/reports_screen.dart';
import 'package:frontend/game/widgets/account_menu.dart';
import 'package:frontend/game/widgets/session_scope.dart';

import '../helpers.dart';
import 'fakes.dart';

/// Lets everything asked in the background arrive.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  late FakeBackend backend;
  late ApiGameSession alex;
  late ApiGameSession sam;
  final stores = <String, (FakeSketchStore, FakeLocalCache)>{};

  /// [token] on their device, with what it kept from earlier visits.
  ApiGameSession onDevice(String token) {
    final (store, cache) = stores.putIfAbsent(token, () => (FakeSketchStore(), FakeLocalCache()));
    return ApiGameSession(
      api: ApiClient(
        baseUrl: 'https://api.example',
        auth: FakeAuthClient(token: token, profile: const AuthProfile()),
        httpClient: backend.client,
      ),
      retryDelay: Duration.zero,
      sketchStore: store,
      localCache: cache,
    );
  }

  /// A launched test session of Alex, its admin, and Sam.
  Future<void> launch() async {
    stores.clear();
    backend = FakeBackend()..serverManagers.add('owner');
    alex = onDevice('alex');
    await alex.start();
    await alex.signUp('Alex');
    await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
    sam = onDevice('sam');
    await sam.start();
    await sam.signUp('Sam');
    final preview = await sam.previewServer(alex.server.code);
    await sam.joinServer(preview, preview.players[1]);
    await alex.startSetup();
    await sam.refreshServer();
    for (final player in [alex, sam]) {
      for (final assignment in player.assignments) {
        await player.submitSetupDrawing(assignment, doodle, 'Rude');
      }
      await player.launch();
    }
    await alex.refreshServer();
    await sam.refreshServer();
    await settle();
  }

  group('the session', () {
    setUp(launch);

    test('blocks a player and shows them again', () async {
      final you = sam.server.players.first;
      backend.messages[sam.server.code] = [(id: 'hurry-1', to: 1, by: 0, day: 1, text: 'Quick!')];
      await sam.refreshModeration();
      expect(sam.moderation.messages.single.by.name, 'Alex');
      await sam.setBlocked(you, blocked: true);
      expect(sam.moderation.blocked, {you.id});
      expect(sam.moderation.messages, isEmpty);
      await sam.setBlocked(you, blocked: false);
      expect(sam.moderation.blocked, isEmpty);
    });

    test('a removed drawing is replaced on every device, also where a copy was kept', () async {
      final drawing = alex.pool.firstWhere((c) => c.artist == 'Sam');
      expect(alex.moderation.canReview, isTrue);
      expect(sam.moderation.canReview, isFalse);
      expect(drawing.sketch.strokes.single.width, doodle.strokes.single.width);

      await sam.report(
        ReportTarget(ReportKind.drawing, sam.pool.firstWhere((c) => c.artist == 'Sam').id),
      );
      await alex.refreshModeration();
      expect(alex.moderation.openReports, 1);
      await alex.decideReport((await alex.reports()).single, remove: true);
      await settle();
      expect(alex.moderation.openReports, 0);
      expect(alex.pool.firstWhere((c) => c.id == drawing.id).sketch.strokes.single.width, 0.02);

      // Sam comes back later: the kept copy is replaced, only once.
      final again = onDevice('sam');
      await again.start();
      await settle();
      final replaced = again.pool.firstWhere((c) => c.id == drawing.id);
      expect(replaced.title, 'Removed drawing');
      expect(replaced.sketch.strokes.single.width, 0.02);
      expect(again.phase, GamePhase.daily);
      final downloads = backend.sketchDownloads.length;
      final third = onDevice('sam');
      await third.start();
      await settle();
      expect(backend.sketchDownloads, hasLength(downloads));
      expect(third.pool.firstWhere((c) => c.id == drawing.id).sketch.strokes.single.width, 0.02);
    });

    test("the game's admins see the reports about a server's admin", () async {
      final drawing = sam.pool.firstWhere((c) => c.artist == 'Alex');
      await sam.report(ReportTarget(ReportKind.drawing, drawing.id), reason: ' Rude ');
      expect(await alex.reports(), isEmpty);
      final owner = onDevice('owner');
      await owner.start();
      await owner.signUp('Olga');
      final report = (await owner.reports(everywhere: true)).single;
      expect((report.author, report.decision), ('Alex', null));
      expect(report.reasons, ['Rude']);
      expect(
        (await owner.reportedSketch(report, everywhere: true)).strokes.single.width,
        doodle.strokes.single.width,
      );
      await owner.decideReport(report, remove: true, everywhere: true);
      expect((await owner.reports(everywhere: true)).single.removed, isTrue);
      expect((await owner.reportedSketch(report, everywhere: true)).strokes.single.width, 0.02);
    });
  });

  Future<void> show(WidgetTester tester, GameSession session, Widget screen) async {
    tester.view.physicalSize = const Size(500, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SessionScope(
        session: session,
        child: MaterialApp(home: screen),
      ),
    );
    await _settle(tester);
  }

  testWidgets('reporting a drawing, a message and a player, and blocking them', (tester) async {
    await tester.runAsync(launch);
    backend.messages[sam.server.code] = [(id: 'hurry-1', to: 1, by: 0, day: 1, text: 'Quick!')];
    await show(
      tester,
      sam,
      FullScreenDrawing(card: sam.pool.firstWhere((c) => c.artist == 'Alex')),
    );
    await tester.tap(find.byTooltip('Report drawing'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Rude');
    await tester.tap(find.widgetWithText(FilledButton, 'Report'));
    await _settle(tester);
    expect(backend.reported.single.content.reasons, ['Rude']);
    expect(find.textContaining('Thank you for the report'), findsOneWidget);

    // Not your own.
    await show(tester, sam, FullScreenDrawing(card: sam.pool.firstWhere((c) => c.artist == 'Sam')));
    expect(find.byTooltip('Report drawing'), findsNothing);

    await show(tester, sam, ModerationScreen(session: sam));
    expect(find.text('Reports'), findsNothing, reason: 'only for the admin');
    expect(find.text('Quick!'), findsOneWidget);
    for (final button in ['Report message', 'Report Alex']) {
      await tester.tap(find.byTooltip(button));
      await _settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Report'));
      await _settle(tester);
    }
    expect([for (final r in backend.reported) r.content.kind], ['drawing', 'message', 'player']);

    await tester.tap(find.text('Block').first);
    await _settle(tester);
    expect(find.text('Block Alex?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Block'));
    await _settle(tester);
    expect(find.text('Blocked'), findsOneWidget);
    expect(find.text('Quick!'), findsNothing);
    await tester.tap(find.text('Unblock'));
    await _settle(tester);
    expect(find.text('Quick!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the admin finds the reports in the account menu and decides', (tester) async {
    await tester.runAsync(launch);
    final id = alex.pool.firstWhere((c) => c.artist == 'Sam').id;
    await tester.runAsync(() async {
      await sam.report(ReportTarget(ReportKind.drawing, id), reason: 'Rude');
      await sam.report(ReportTarget.player(sam.server.players[1]));
      await alex.refreshModeration();
    });
    await show(
      tester,
      alex,
      Scaffold(
        appBar: AppBar(actions: [AccountMenu(session: alex)]),
      ),
    );
    await tester.tap(find.byTooltip('Account: reports wait on you'));
    await _settle(tester);
    expect(find.text('2 reports to decide'), findsOneWidget);
    await tester.tap(find.text('Report or block'));
    await _settle(tester);
    await tester.tap(find.text('2 wait for you to decide'));
    await _settle(tester);
    expect(find.byType(ReportsScreen), findsOneWidget);
    expect(find.text('Reported because: "Rude"'), findsOneWidget);

    // Newest first: the player's name, then the drawing.
    await tester.tap(find.text('Keep it').first);
    await _settle(tester);
    expect(find.text("Sam's name"), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await _settle(tester);
    expect(find.text("Remove Sam's drawing?"), findsOneWidget);
    expect(backend.removedDrawings, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
    await _settle(tester);
    expect(backend.removedDrawings, {id});
    expect(find.text('No reports.'), findsOneWidget);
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
