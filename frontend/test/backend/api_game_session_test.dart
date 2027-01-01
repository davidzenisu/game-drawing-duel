import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/api/api.dart' as api;
import 'package:frontend/backend/api_client.dart';
import 'package:frontend/backend/api_game_session.dart';
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/game/sketch_json.dart';
import 'package:frontend/game/game_session.dart';
import 'package:frontend/game/rules/achievements.dart';
import 'package:frontend/game/rules/campaign.dart';
import 'package:frontend/game/rules/content.dart';
import 'package:frontend/game/rules/daily_loop.dart';
import 'package:frontend/game/rules/gacha.dart';
import 'package:frontend/game/rules/models.dart';
import 'package:frontend/game/rules/progress.dart';
import 'package:frontend/game/rules/setup_plan.dart';
import 'package:frontend/game/rules/themes.dart';
import 'package:frontend/game/rules/trading_post.dart';
import 'package:frontend/game/rules/upgrades.dart';
import 'package:http/http.dart' as http;

import 'fakes.dart';

ApiGameSession sessionWith(FakeAuthClient auth, FakeBackend backend) => ApiGameSession(
  api: ApiClient(baseUrl: 'https://api.example/', auth: auth, httpClient: backend.client),
);

void main() {
  test('without a previous sign-in, the player has to sign in', () async {
    final auth = FakeAuthClient();
    final backend = FakeBackend();
    final session = sessionWith(auth, backend);
    expect(session.phase, GamePhase.loading);

    await session.start();
    expect(session.phase, GamePhase.signIn);
    expect(session.signInProblem, isNull);
    expect(backend.requests, isEmpty);

    // Cancelled, or on the web the page is being left.
    await session.signIn();
    expect(auth.signIns, 1);
    expect(session.phase, GamePhase.signIn);
    expect(session.signInProblem, isNull);
  });

  test('a sign-in that returns to the app loads the player', () async {
    final auth = FakeAuthClient(
      profile: const AuthProfile(),
      tokenError: Exception('login_required'),
    );
    final backend = FakeBackend()
      ..players['test-token'] = {'id': 'player-uuid-3', 'first_name': 'Sam'};
    final session = sessionWith(auth, backend);
    await session.start();
    expect(session.phase, GamePhase.signIn);
    expect(session.signInProblem, isNotNull);

    auth
      ..tokenError = null
      ..signInProfile = const AuthProfile(givenName: 'Sam');
    await session.signIn();
    expect(session.phase, GamePhase.server);
    expect(session.you.name, 'Sam');
    expect(session.signInProblem, isNull);
  });

  test('no connection to renew the token keeps the sign-in and offers to try again', () async {
    final auth = FakeAuthClient(
      profile: const AuthProfile(),
      tokenError: http.ClientException('No connection'),
    );
    final backend = FakeBackend()
      ..players['test-token'] = {'id': 'player-uuid-3', 'first_name': 'Sam'};
    final session = sessionWith(auth, backend);
    await session.start();
    expect(session.phase, GamePhase.loadFailed);

    auth.tokenError = null;
    await session.retryLoading();
    expect(session.phase, GamePhase.server);
  });

  test('a new account goes to signup, prefilled from the social login', () async {
    final backend = FakeBackend();
    final session = sessionWith(
      FakeAuthClient(
        profile: const AuthProfile(givenName: 'Pat', name: 'Pat Doe'),
      ),
      backend,
    );

    await session.start();
    expect(session.phase, GamePhase.signup);
    expect(session.suggestedFirstName, 'Pat');

    final request = backend.requests.single;
    expect(request.method, 'GET');
    expect(request.url.toString(), 'https://api.example/me');
    expect(request.headers['Authorization'], 'Bearer test-token');
  });

  test('signing up creates the player and moves on', () async {
    final backend = FakeBackend();
    final session = sessionWith(
      FakeAuthClient(profile: const AuthProfile(name: 'Pat Doe')),
      backend,
    );
    await session.start();

    await session.signUp('  Patricia ');
    expect(session.phase, GamePhase.server);
    expect(session.you.name, 'Patricia');
    expect(session.you.isYou, isTrue);

    final put = backend.requests.firstWhere((r) => r.method == 'PUT');
    expect(put.body, '{"first_name":"Patricia","accept_terms":true}');
    expect(put.headers['Content-Type'], startsWith('application/json'));
  });

  test('signing out returns to the sign-in', () async {
    final auth = FakeAuthClient(profile: const AuthProfile(givenName: 'Sam'));
    final backend = FakeBackend()
      ..players['test-token'] = {'id': 'player-uuid-3', 'first_name': 'Sam'};
    final session = sessionWith(auth, backend);
    await session.start();
    expect(session.phase, GamePhase.server);

    await session.signOut();
    expect(auth.signOuts, 1);
    expect(session.phase, GamePhase.signIn);
    expect(session.suggestedFirstName, isEmpty);
    expect(() => session.you, throwsStateError);
  });

  test('a returning player skips the signup', () async {
    final backend = FakeBackend()
      ..players['test-token'] = {'id': 'player-uuid-3', 'first_name': 'Sam'};
    final session = sessionWith(
      FakeAuthClient(profile: const AuthProfile(nickname: 'sam')),
      backend,
    );

    await session.start();
    expect(session.phase, GamePhase.server);
    expect(session.you.name, 'Sam');
  });

  test('a failing sign-in is shown on the sign-in screen', () async {
    final session = sessionWith(
      FakeAuthClient(restoreError: Exception('popup blocked')),
      FakeBackend(),
    );
    await session.start();
    expect(session.phase, GamePhase.signIn);
    expect(session.signInProblem, contains('popup blocked'));
  });

  test('a missing configuration is explained instead of crashing', () async {
    final session = ApiGameSession(
      api: null,
      signInProblem: 'Sign-in is not configured (missing API_URL).',
    );
    await session.start();
    expect(session.phase, GamePhase.signIn);
    expect(session.signInProblem, contains('API_URL'));
    await expectLater(session.signIn(), throwsStateError);
  });

  group('servers', () {
    late FakeBackend backend;
    late FakeSketchStore store;
    late ApiGameSession admin;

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

    Future<ApiGameSession> signedUpAgain(String token) async {
      final session = ApiGameSession(
        api: ApiClient(
          baseUrl: 'https://api.example',
          auth: FakeAuthClient(token: token, profile: const AuthProfile()),
          httpClient: backend.client,
        ),
        retryDelay: Duration.zero,
        sketchStore: store,
      );
      await session.start();
      return session;
    }

    setUp(() async {
      backend = FakeBackend();
      store = FakeSketchStore();
      admin = await signedUp('alex', 'Alex');
    });

    /// Whether the app asked for your pulls and stars since the requests
    /// were last cleared, rather than taking them from an action's answer.
    bool gachaAsked() =>
        backend.requests.any((r) => r.method == 'GET' && r.url.path.endsWith('/gacha'));

    test('creating a server opens its lobby with you as admin', () async {
      expect(admin.phase, GamePhase.server);
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      expect(admin.phase, GamePhase.lobby);
      expect(admin.server.code, '123456');
      expect(admin.server.isAdmin, isTrue);
      expect(admin.server.players.map((p) => p.name), ['Alex', 'Sam', 'Robin', 'Kim', 'Jo']);
      expect(admin.you.name, 'Alex');
      expect(admin.you.isYou, isTrue);
      expect(admin.server.joined, {admin.you.id});
      expect(admin.otherPlayers, hasLength(4));
    });

    test('test sessions are created as such and can start without everyone', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      expect(backend.requests.last.body, contains('"is_test":true'));
      expect(admin.server.isTest, isTrue);
      expect(admin.server.everyoneJoined, isFalse);
      expect(admin.server.canStart, isTrue);
    });

    test('regular servers wait for everyone', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      expect(backend.requests.last.body, contains('"is_test":false'));
      expect(admin.server.isTest, isFalse);
      expect(admin.server.canStart, isFalse);
    });

    test('friends preview the roster, claim a seat and show up in the lobby', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final sam = await signedUp('sam', 'Sam');

      final preview = await sam.previewServer('123456');
      expect(preview.isAdmin, isFalse);
      expect(preview.joined, {'seat-0'});
      expect(preview.players.where((p) => p.isYou), isEmpty);

      await sam.joinServer(preview, preview.players[1]);
      expect(sam.phase, GamePhase.lobby);
      expect(sam.you.name, 'Sam');
      expect(sam.server.joined, {'seat-0', 'seat-1'});
      expect(backend.requests.last.url.path, '/servers/123456/seats/1/claim');

      await admin.refreshServer();
      expect(admin.server.joined, {'seat-0', 'seat-1'});
    });

    test('a taken seat is rejected with the API message', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final sam = await signedUp('sam', 'Sam');
      final kim = await signedUp('kim', 'Kim');
      final preview = await kim.previewServer('123456');
      await sam.joinServer(await sam.previewServer('123456'), preview.players[1]);

      await expectLater(
        kim.joinServer(preview, preview.players[1]),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'This seat is taken')),
      );
      expect(kim.phase, GamePhase.server);
    });

    test('coming back opens the lobby of your newest server', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final again = await signedUpAgain('alex');
      expect(again.phase, GamePhase.lobby);
      expect(again.server.code, '123456');
    });

    group('several servers', () {
      late FakeLocalCache cache;

      Future<ApiGameSession> onDevice(String token) async {
        final session = ApiGameSession(
          api: ApiClient(
            baseUrl: 'https://api.example',
            auth: FakeAuthClient(token: token, profile: const AuthProfile()),
            httpClient: backend.client,
          ),
          localCache: cache,
        );
        await session.start();
        return session;
      }

      setUp(() => cache = FakeLocalCache());

      test(
        'you create another server and switch back and forth; the device opens the last one',
        () async {
          final alex = await onDevice('alex');
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
          expect(alex.myServers.map((s) => s.code), ['123456']);
          expect(alex.returnServerCode, isNull);

          await alex.addServer();
          expect(alex.phase, GamePhase.server);
          expect(alex.returnServerCode, '123456');
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], speed: true);
          expect(alex.phase, GamePhase.lobby);
          expect(alex.server.code, '123457');
          expect(alex.returnServerCode, isNull);
          await alex.refreshMyServers();
          expect(alex.myServers.map((s) => s.code), ['123457', '123456']);
          expect(alex.myServers.first.isSpeed, isTrue);

          await alex.switchServer('123456');
          expect(alex.phase, GamePhase.lobby);
          expect(alex.server.code, '123456');
          expect(
            (await onDevice('alex')).server.code,
            '123456',
            reason: 'the last one, not the newest',
          );

          await alex.switchServer('123457');
          expect((await onDevice('alex')).server.code, '123457');
          // On another device, the newest one as before.
          expect((await signedUpAgain('alex')).server.code, '123457');
        },
      );

      test('the create or join screen leads back to the server you came from', () async {
        final alex = await onDevice('alex');
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        await alex.addServer();
        await alex.switchServer(alex.returnServerCode!);
        expect(alex.phase, GamePhase.lobby);
        expect(alex.server.code, '123456');
        expect(alex.returnServerCode, isNull);
      });

      test('another server waiting on you shows', () async {
        final alex = await onDevice('alex');
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        await alex.addServer();
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        backend.waitingOn.add(('123456', backend.players['alex']!['id'] as String));
        await alex.refreshMyServers();
        expect(alex.otherServerWaiting, isTrue);
        expect(alex.myServers.last.waitingOnYou, isTrue);

        await alex.switchServer('123456');
        expect(alex.otherServerWaiting, isFalse, reason: "it's the one you're on");
      });

      test(
        'three regular servers are the most; speed sessions and test sessions do not count',
        () async {
          final alex = await onDevice('alex');
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
          await alex.addServer();
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], speed: true);
          await alex.addServer();
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
          await alex.addServer();
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
          await alex.refreshMyServers();
          expect(alex.atServerLimit, isFalse);
          await alex.addServer();
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
          await alex.refreshMyServers();
          expect(alex.atServerLimit, isTrue);
        },
      );

      test('a cancelled server leads back to another one of yours', () async {
        final alex = await onDevice('alex');
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        await alex.addServer();
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        await alex.cancelServer();
        expect(alex.phase, GamePhase.server);
        expect(alex.returnServerCode, '123456');
        expect(alex.myServers.map((s) => s.code), ['123456']);
      });
    });

    test('unknown codes are reported', () async {
      await expectLater(admin.previewServer('999999'), throwsA(isA<ApiException>()));
    });

    Future<List<ApiGameSession>> everyoneJoins() async {
      final friends = <ApiGameSession>[];
      for (final (i, name) in ['Sam', 'Robin', 'Kim', 'Jo'].indexed) {
        final friend = await signedUp(name.toLowerCase(), name);
        final preview = await friend.previewServer('123456');
        await friend.joinServer(preview, preview.players[i + 1]);
        friends.add(friend);
      }
      return friends;
    }

    test('only the admin can start, and everyone follows into the setup', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final friends = await everyoneJoins();
      final sam = friends.first;
      expect(sam.server.canStart, isFalse, reason: 'only the admin starts');

      await admin.refreshServer();
      expect(admin.server.canStart, isTrue);
      await admin.startSetup();
      expect(backend.requests.last.url.path, '/servers/123456/assignments');
      expect(admin.phase, GamePhase.setup);

      await sam.refreshServer();
      expect(sam.phase, GamePhase.setup);
      expect(sam.assignments.map((a) => a.prompt), SetupPlan.promptsFor(5));
      expect(sam.assignments.map((a) => a.subject.name), [
        'Robin',
        'Robin',
        'Kim',
        'Jo',
        'Alex',
        'Robin',
      ]);
      final alter = sam.assignments[1];
      expect(alter.basedOn, sam.assignments[0].id);
      expect(
        alter.hint,
        'Starter prompt of the alter',
        reason: "each assignment's own starter prompt",
      );
      expect(sam.isUnlocked(alter), isFalse, reason: 'the basic is not drawn yet');
    });

    test('a test session starts with whoever joined', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      expect(admin.phase, GamePhase.setup);
      expect(admin.assignments.map((a) => a.prompt), SetupPlan.testPrompts);
      expect(
        admin.assignments.map((a) => a.subject.isYou),
        everyElement(isFalse),
        reason: 'the others, joined or not',
      );
      expect(admin.assignments.map((a) => a.subject.id).toSet(), hasLength(3));
    });

    test('coming back during the setup opens your assignments', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      final again = await signedUpAgain('alex');
      expect(again.phase, GamePhase.setup);
      expect(again.assignments, hasLength(3));
    });

    const doodle = Sketch([
      Stroke(color: Color(0xFF000000), width: 0.016, points: [Offset(0.1, 0.2), Offset(0.3, 0.4)]),
    ]);

    test('setup drawings are uploaded with their title', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      final knight = admin.assignments[1];
      expect(admin.setupDrawing(knight), isNull);

      await admin.submitSetupDrawing(knight, doodle, '  Sir Alex ');
      final put = backend.requests.last;
      expect(put.method, 'PUT');
      expect(
        put.url.path,
        '/servers/123456/assignments/${knight.id.substring('assignment-'.length)}/drawing',
      );
      expect(jsonDecode(put.body), {'title': 'Sir Alex', 'sketch': SketchJson.encode(doodle)});

      final card = admin.setupDrawing(knight)!;
      expect(card.title, 'Sir Alex');
      expect(card.rarity, Rarity.adventurer);
      expect(card.prompt, SetupPrompt.knight.label);
      expect((card.artist, card.subject), ('Alex', knight.subject.name));
      expect(card.sketch, same(doodle), reason: 'no need to download what you just drew');
      expect(admin.setupComplete, isFalse);
    });

    test('coming back during the setup loads your drawings', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');

      final again = await signedUpAgain('alex');
      expect(again.phase, GamePhase.setup);
      final card = again.setupDrawing(again.assignments.first)!;
      expect(card.title, 'Basic');
      expect(card.sketch.strokes.single.points, doodle.strokes.single.points);
      expect(again.setupDrawing(again.assignments[1]), isNull);
    });

    test('a drawing that fails to download is tried again', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');
      final id = admin.setupDrawing(admin.assignments.first)!.id;
      backend.failures['/characters/sketches'] = [null, 503];

      final again = await signedUpAgain('alex');
      expect(again.phase, GamePhase.setup);
      expect(again.setupDrawing(again.assignments.first)!.sketch.strokes, hasLength(1));
      expect(backend.sketchDownloads.where((d) => d == id), hasLength(3));
    });

    test('a drawing download gives up after a few tries, or right away when it is gone', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');
      final id = admin.setupDrawing(admin.assignments.first)!.id;

      backend.failures['/characters/sketches'] = [503, 503, 503];
      expect((await signedUpAgain('alex')).phase, GamePhase.loadFailed);
      expect(backend.sketchDownloads.where((d) => d == id), hasLength(3));

      // Left out of the batch, then asked for alone: gone, not tried again.
      backend.requests.clear();
      backend.missingSketches.add(id);
      expect((await signedUpAgain('alex')).phase, GamePhase.loadFailed);
      expect(backend.sketchDownloads.where((d) => d == id), hasLength(2));
      expect(backend.requests.where((r) => r.url.path == '/characters/$id/sketch'), hasLength(1));
    });

    test('drawings download in one request, or one by one from an older backend', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      for (final assignment in admin.assignments) {
        await admin.submitSetupDrawing(assignment, doodle, assignment.prompt.label);
      }
      final ids = {for (final a in admin.assignments) admin.setupDrawing(a)!.id};
      expect(ids.length, greaterThan(1));

      backend.requests.clear();
      final again = await signedUpAgain('alex');
      expect(again.setupDrawing(again.assignments.last)!.sketch.strokes, hasLength(1));
      expect(backend.requests.where((r) => r.url.path.endsWith('/sketch')), isEmpty);
      expect(backend.requests.where((r) => r.url.path == '/characters/sketches'), hasLength(1));
      expect(backend.sketchDownloads.toSet(), ids);

      store = FakeSketchStore();
      backend
        ..noSketchBatches = true
        ..requests.clear();
      final older = await signedUpAgain('alex');
      expect(older.setupDrawing(older.assignments.last)!.sketch.strokes, hasLength(1));
      expect(backend.requests.where((r) => r.url.path.endsWith('/sketch')), hasLength(ids.length));
    });

    test('drawings are kept on the device and not downloaded again', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');
      final id = admin.setupDrawing(admin.assignments.first)!.id;

      // The first visit on this device downloads it, and keeps it.
      expect(
        (await signedUpAgain('alex')).setupDrawing(admin.assignments.first)!.sketch.strokes,
        hasLength(1),
      );
      expect(backend.sketchDownloads, [id]);
      await pumpEventQueue();
      expect(store.sketches.keys, [id]);

      backend.requests.clear();
      final again = await signedUpAgain('alex');
      expect(
        again.setupDrawing(again.assignments.first)!.sketch.strokes.single.points,
        doodle.strokes.single.points,
      );
      expect(backend.sketchDownloads, isEmpty);

      await again.signOut();
      expect(store.sketches, isEmpty, reason: 'the next player on this device starts fresh');
    });

    test('what you just drew is kept on the device right away', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      final alex = await signedUpAgain('alex');
      await alex.submitSetupDrawing(alex.assignments.first, doodle, 'Basic');
      await pumpEventQueue();
      final id = alex.setupDrawing(alex.assignments.first)!.id;
      expect(store.sketches.keys, [id]);
      expect(backend.sketchDownloads, isEmpty);
    });

    test('a broken copy is downloaded again', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');
      final id = admin.setupDrawing(admin.assignments.first)!.id;
      store.sketches[id] = '{"strokes": "nope"}';

      final again = await signedUpAgain('alex');
      expect(again.setupDrawing(again.assignments.first)!.sketch.strokes, hasLength(1));
      expect(backend.sketchDownloads, [id]);
      await pumpEventQueue();
      expect(store.sketches[id], isNot(contains('nope')));
    });

    test('without storage on the device, drawings are downloaded every time', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await admin.submitSetupDrawing(admin.assignments.first, doodle, 'Basic');
      store.broken = true;

      final again = await signedUpAgain('alex');
      expect(again.phase, GamePhase.setup);
      expect(again.setupDrawing(again.assignments.first)!.sketch.strokes, hasLength(1));
      await again.signOut();
      expect(again.phase, GamePhase.signIn);
    });

    Future<void> drawAll(ApiGameSession player) async {
      for (final assignment in player.assignments) {
        await player.submitSetupDrawing(assignment, doodle, assignment.prompt.label);
      }
    }

    for (final speed in [false, true]) {
      test(
        'the Christmas days, ${speed ? 'all on one date in speed mode' : 'counted from today'}',
        () async {
          final alex = await signedUp('alex', 'Alex');
          await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: !speed, speed: speed);
          if (!speed) {
            await alex.startSetup();
            await drawAll(alex);

            await alex.launch();
            expect(alex.day, 1);
          }
          List<bool> daysAround(int date) => withClock(
            Clock.fixed(DateTime.utc(2026, 12, date, 12)),
            () => [for (var d = -3; d <= 2; d++) alex.isChristmas(alex.day + d)],
          );
          expect(
            daysAround(26),
            speed ? everyElement(isTrue) : [false, true, true, true, true, false],
            reason: 'December 23 to 28',
          );
          expect(daysAround(10), everyElement(isFalse));
        },
      );
    }

    test("a day's calendar date, by the weekday of today's theme", () async {
      final alex = await signedUp('alex', 'Alex');
      await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await alex.startSetup();
      await drawAll(alex);
      await alex.launch();
      expect(alex.day, 1);

      // In December 2026, the 21st is a Monday.
      final today = 21 + alex.theme.weekday;
      for (final (reason, off) in [
        ('today', 0),
        ('loaded before midnight', 1),
        ('a clock behind', -1),
      ]) {
        withClock(Clock.fixed(DateTime.utc(2026, 12, today + off, 12)), () {
          expect(alex.dateOf(1), DateTime.utc(2026, 12, today), reason: reason);
          expect(alex.dateOf(15), DateTime.utc(2026, 12, today + 14), reason: reason);
          expect(alex.dateOf(alex.nextWeekStart), DateTime.utc(2026, 12, 28), reason: reason);
        });
      }
      expect(weekdayDate(DateTime.utc(2026, 12, 28)), 'Monday, 28 December');
      expect(alex.dayLabel(26), 'day 26', reason: "a test session's days move on by hand");
      expect(alex.backOn(3), 'back on day 4');
      expect(alex.backOn(1), 'back tomorrow');
    });

    test('cancelling the setup sends everyone back to the server screen', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final sam = (await everyoneJoins()).first;
      await admin.startSetup();
      await sam.refreshServer();
      expect(sam.phase, GamePhase.setup);

      await sam.cancelServer();
      expect(backend.requests.last.method, 'DELETE');
      expect(backend.requests.last.url.path, '/servers/123456');
      expect(sam.phase, GamePhase.server);
      expect(sam.serverNotice, isNull, reason: 'Sam knows, Sam cancelled');
      expect(sam.assignments, isEmpty);

      await admin.refreshServer();
      expect(admin.phase, GamePhase.server);
      expect(admin.serverNotice, 'Sam cancelled server 123456.');
      expect(backend.requests.last.url.path, '/servers/123456/dismiss');

      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      expect(admin.phase, GamePhase.lobby);
      expect(admin.serverNotice, isNull);
    });

    test('players returning to a cancelled server are told once', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final sam = (await everyoneJoins()).first;
      await sam.cancelServer();

      final back = await signedUpAgain('alex');
      expect(back.phase, GamePhase.server);
      expect(back.serverNotice, 'Sam cancelled server 123456.');
      final later = await signedUpAgain('alex');
      expect(later.phase, GamePhase.server);
      expect(later.serverNotice, isNull);
    });

    test('a running game cancelled by someone else ends on your next action', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      final sam = await signedUp('sam', 'Sam');
      final preview = await sam.previewServer('123456');
      await sam.joinServer(preview, preview.players[1]);
      await admin.startSetup();
      await sam.refreshServer();
      await drawAll(admin);
      await admin.launch();
      await drawAll(sam);
      await sam.launch();
      expect(sam.phase, GamePhase.daily);

      await sam.cancelServer();
      await expectLater(admin.pull(1), throwsA(isA<ApiException>()));
      expect(admin.phase, GamePhase.server);
      expect(admin.serverNotice, 'Sam cancelled server 123456.');
      expect(admin.pool, isEmpty);
    });

    test('cancelled servers cannot be joined', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      await admin.cancelServer();
      final sam = await signedUp('sam', 'Sam');
      await expectLater(sam.previewServer('123456'), throwsA(isA<ApiException>()));
    });

    test('the game launches once everyone finished their drawings', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      final sam = await signedUp('sam', 'Sam');
      final preview = await sam.previewServer('123456');
      await sam.joinServer(preview, preview.players[1]);
      expect(sam.phase, GamePhase.setup, reason: 'joining late, Sam draws along');

      await drawAll(admin);
      await admin.launch();
      expect(admin.phase, GamePhase.setup);
      expect(admin.waitingForLaunch, isTrue);
      expect(
        backend.requests.where((r) => r.method == 'POST').last.url.path,
        '/servers/123456/setup/done',
      );

      await drawAll(sam);
      await sam.refreshServer();
      expect(sam.server.setupDone, {admin.server.players.first.id});
      await sam.launch();
      expect(sam.phase, GamePhase.daily);
      expect(sam.pool, hasLength(6));
      expect(sam.collection.map((o) => o.card.artist), everyElement('Sam'));
      expect(sam.collection, hasLength(3));
      expect((sam.day, sam.theme), (1, DailyTheme.forest));
      expect(sam.promptCandidates.map((p) => p.name), [
        'Alex',
        'Robin',
        'Kim',
        'Jo',
      ], reason: 'anyone but Sam');
      expect(
        sam.promptTheme,
        DailyTheme.snow,
        reason: "the theme of day 4, the challenger's fight day",
      );
      expect(sam.promptToDraw, isNull, reason: 'nothing was written yet');

      await admin.refreshServer();
      expect(admin.phase, GamePhase.daily);
      expect(admin.collection.map((o) => o.card.title), [
        'A legend',
        'Knight',
        'Basic',
      ], reason: 'rarest first');
      expect(
        identical(admin.collection, admin.collection),
        isTrue,
        reason: 'sorted once, not on every read',
      );
      final before = admin.collection;
      await admin.refreshServer();
      expect(
        identical(admin.collection, before),
        isFalse,
        reason: 'sorted again once the collection was reloaded',
      );
      expect(admin.collection.first.card.title, 'A legend');
      expect(admin.tickets, 10, reason: 'the launch bonus');
      expect(admin.isMockup, isFalse);
      expect(admin.refreshInterval, const Duration(seconds: 5));
    });

    for (final old in [false, true]) {
      test(
        'gifts load with the day and their pulls count once accepted${old ? ', from an older backend too' : ''}',
        () async {
          // An app still open while the backend deploys reads both answers.
          backend.oldBackend = old;
          await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
          await admin.startSetup();
          await drawAll(admin);
          await admin.launch();
          expect(admin.gifts, isEmpty);

          // An admin sends one; it shows with the next refresh, not before.
          backend.gifts.add((
            id: 'gift-1',
            message: 'Sorry!',
            pulls: 3,
            serverCode: '123456',
            positions: null,
          ));
          expect(admin.gifts, isEmpty);
          await admin.refreshDay();
          expect(backend.requests.any((r) => r.url.path == '/servers/123456/gifts'), isTrue);
          expect([for (final g in admin.gifts) (g.message, g.pulls)], [('Sorry!', 3)]);
          final before = admin.tickets;

          backend.requests.clear();
          await admin.acceptGift(admin.gifts.single);
          expect(
            backend.requests.any(
              (r) => r.method == 'POST' && r.url.path == '/servers/123456/gifts/gift-1/accept',
            ),
            isTrue,
          );
          expect(
            gachaAsked(),
            old,
            reason: 'the pulls come with the answer, if the backend sends them',
          );
          expect(admin.gifts, isEmpty);
          expect(admin.tickets, before + 3);
        },
      );
    }

    test(
      "the server's players post suggestions and upvote each other's, already in the lobby",
      () async {
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
        final sam = await signedUp('sam', 'Sam');
        await sam.joinServer(
          await sam.previewServer('123456'),
          (await sam.previewServer('123456')).players[1],
        );

        expect(await admin.suggestions(), isEmpty);
        final idea = await sam.suggest(
          kind: SuggestionKind.idea,
          title: ' Dark mode ',
          description: 'For night owls.',
        );
        expect((idea.title, idea.author, idea.yours, idea.votes), ('Dark mode', 'Sam', true, 0));
        await admin.suggest(kind: SuggestionKind.bug, title: 'Crash', description: 'On undo.');

        final board = await admin.suggestions();
        expect(
          [for (final s in board) (s.kind, s.title, s.yours)],
          [(SuggestionKind.bug, 'Crash', true), (SuggestionKind.idea, 'Dark mode', false)],
          reason: 'newest first while nobody upvoted',
        );
        final voted = await admin.voteOn(board.last, up: true);
        expect((voted.votes, voted.voted), (1, true));
        expect(
          backend.requests.any(
            (r) => r.method == 'PUT' && r.url.path == '/servers/123456/suggestions/${idea.id}/vote',
          ),
          isTrue,
        );
        expect((await sam.suggestions()).first.title, 'Dark mode', reason: 'most upvoted first');
        final takenBack = await admin.voteOn(voted, up: false);
        expect((takenBack.votes, takenBack.voted), (0, false));
        await expectLater(
          admin.voteOn(board.first, up: true),
          throwsA(isA<ApiException>()),
          reason: 'not your own',
        );

        // Authors remove their own; server admins any.
        expect(
          [for (final s in await sam.suggestions()) (s.title, s.removable)],
          [('Crash', false), ('Dark mode', true)],
        );
        await expectLater(sam.removeSuggestion(board.first), throwsA(isA<ApiException>()));
        await sam.removeSuggestion(idea);
        expect((await admin.suggestions()).map((s) => s.title), ['Crash']);
        backend.serverManagers.add('sam');
        expect((await sam.suggestions()).single.removable, isTrue);
        await sam.removeSuggestion(board.first);
        expect(await admin.suggestions(), isEmpty);
      },
    );

    test("the server's players comment on suggestions, while they take comments", () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final sam = await signedUp('sam', 'Sam');
      await sam.joinServer(
        await sam.previewServer('123456'),
        (await sam.previewServer('123456')).players[1],
      );
      final idea = await sam.suggest(
        kind: SuggestionKind.idea,
        title: 'Dark mode',
        description: 'For night owls.',
      );
      expect(idea.comments, 0);
      expect(await admin.suggestionComments(idea), isEmpty);

      final comment = await admin.commentOn(idea, ' Same here, on my phone. ');
      expect(
        (comment.author, comment.text, comment.yours, comment.removable),
        ('Alex', 'Same here, on my phone.', true, true),
      );
      expect(
        backend.requests.any(
          (r) =>
              r.method == 'POST' && r.url.path == '/servers/123456/suggestions/${idea.id}/comments',
        ),
        isTrue,
      );
      await sam.commentOn(idea, 'Only at night, though.');
      expect(
        [for (final c in await sam.suggestionComments(idea)) (c.author, c.yours, c.removable)],
        [('Alex', false, false), ('Sam', true, true)],
        reason: 'oldest first',
      );
      expect((await sam.suggestions()).single.comments, 2);

      // Authors remove their own; server admins any.
      await expectLater(sam.removeComment(idea, comment), throwsA(isA<ApiException>()));
      await admin.removeComment(idea, comment);
      backend.serverManagers.add('alex');
      await admin.removeComment(idea, (await admin.suggestionComments(idea)).single);
      expect(await sam.suggestionComments(idea), isEmpty);

      // Rejected ones take no more.
      final rejected = await admin.setSuggestionStatus(idea, SuggestionStatus.rejected);
      expect(rejected.commentable, isFalse);
      await expectLater(sam.commentOn(rejected, 'But why?'), throwsA(isA<ApiException>()));
    });

    test('server admins work on the board of a server they have no seat on', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      final idea = await admin.suggest(
        kind: SuggestionKind.idea,
        title: 'Dark mode',
        description: 'For night owls.',
      );
      final sam = await signedUp('sam', 'Sam');
      await expectLater(sam.suggestions(serverCode: '123456'), throwsA(isA<ApiException>()));

      backend.serverManagers.add('sam');
      expect((await sam.boardServers()).map((s) => s.code), ['123456']);
      final theirs = (await sam.suggestions(serverCode: '123456')).single;
      expect(
        (theirs.serverCode, theirs.author, theirs.yours, theirs.removable),
        ('123456', 'Alex', false, true),
      );
      final changed = await sam.setSuggestionStatus(theirs, SuggestionStatus.inProgress);
      expect((changed.serverCode, changed.status), ('123456', SuggestionStatus.inProgress));
      final comment = await sam.commentOn(theirs, 'On it.');
      expect((comment.author, comment.yours, comment.byAdmin), ('Sam', true, true));

      final seen = (await admin.suggestionComments(idea)).single;
      expect((seen.author, seen.yours, seen.byAdmin, seen.reportable), ('Sam', false, true, false));
      final own = await admin.commentOn(idea, 'Thanks!');
      expect((own.byAdmin, own.reportable), (false, false));
      await sam.removeComment(theirs, comment);
      await sam.removeSuggestion(theirs);
      expect(await admin.suggestions(), isEmpty);
    });

    test(
      'server admins set a status; the author confirms it fixed and gets a pull as a gift',
      () async {
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        final sam = await signedUp('sam', 'Sam');
        await sam.joinServer(
          await sam.previewServer('123456'),
          (await sam.previewServer('123456')).players[1],
        );
        final idea = await sam.suggest(
          kind: SuggestionKind.idea,
          title: 'Dark mode',
          description: 'For night owls.',
        );
        expect((idea.status, idea.confirmable), (SuggestionStatus.open, false));

        await expectLater(
          admin.setSuggestionStatus(idea, SuggestionStatus.inReview),
          throwsA(isA<ApiException>()),
        );
        backend.serverManagers.add('alex');
        final inReview = await admin.setSuggestionStatus(idea, SuggestionStatus.inReview);
        expect(inReview.status, SuggestionStatus.inReview);
        expect(
          backend.requests.any(
            (r) =>
                r.method == 'PUT' && r.url.path == '/servers/123456/suggestions/${idea.id}/status',
          ),
          isTrue,
        );
        await expectLater(
          admin.confirmFixed(inReview),
          throwsA(isA<ApiException>()),
          reason: 'not their own',
        );

        final mine = (await sam.suggestions()).single;
        expect(mine.confirmable, isTrue);
        final done = await sam.confirmFixed(mine);
        expect((done.status, done.confirmable), (SuggestionStatus.done, false));
        expect(
          [for (final g in sam.gifts) (g.message, g.pulls)],
          [('Dark mode has been fixed. Thank you for reporting it.', 1)],
          reason: 'loaded again right away',
        );
      },
    );

    test('admins list the drawings of any server and load their strokes', () async {
      backend.serverManagers.add('alex');
      admin = await signedUpAgain('alex');
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();

      final drawings = await admin.serverDrawings('123456');
      expect(backend.requests.last.url.path, '/manage/servers/123456/drawings');
      expect(drawings, isNotEmpty);
      expect(
        drawings.every((d) => d.day == null && d.date == null),
        isTrue,
        reason: 'setup drawings only',
      );
      expect(drawings.first.artist, 'Alex');

      // From an admin who isn't on that server.
      backend.serverManagers.add('kim');
      final viewer = await signedUp('kim', 'Kim');
      final sketch = await viewer.drawingSketch(drawings.first.id);
      expect(backend.requests.last.url.path, '/manage/characters/${drawings.first.id}/sketch');
      expect(sketch.strokes, isNotEmpty);

      final export = await viewer.drawingExport('123456');
      expect(backend.requests.last.url.path, '/manage/servers/123456/drawings/export');
      expect(export.code, '123456');
      expect([
        for (final d in export.drawings) d['id'],
      ], unorderedEquals([for (final d in drawings) d.id]));
      expect((export.drawings.first['artist']! as Map)['name'], isA<String>());
    });

    test('admins list servers and send gifts, which can reach themselves', () async {
      backend.serverManagers.add('alex');
      // Signed in again, to learn the permission.
      admin = await signedUpAgain('alex');
      expect(admin.canManageServers, isTrue);
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      expect(admin.gifts, isEmpty);

      final servers = await admin.giftServers();
      expect(backend.requests.last.url.path, '/manage/servers');
      expect(servers.single.code, '123456');
      expect([for (final p in servers.single.players) (p.name, p.joined)].first, ('Alex', true));

      final sent = await admin.sendGift(
        message: 'Sorry!',
        pulls: 3,
        serverCode: '123456',
        positions: [0],
      );
      final post = backend.requests.firstWhere((r) => r.url.path == '/manage/gifts');
      expect(jsonDecode(post.body), {
        'message': 'Sorry!',
        'pulls': 3,
        'stars': 0,
        'server_code': '123456',
        'positions': [0],
      });
      expect(sent, 1);
      // You were one of them: it waits on your board.
      expect(admin.gifts.single.message, 'Sorry!');
      final before = admin.tickets;

      await admin.acceptGift(admin.gifts.single);
      expect(backend.requests.any((r) => r.url.path.endsWith('/gifts/gift-1/accept')), isTrue);
      expect(admin.gifts, isEmpty);
      expect(admin.tickets, before + 3);

      // To every server: no server code.
      await admin.sendGift(message: 'For everyone', pulls: 1);
      expect(jsonDecode(backend.requests.lastWhere((r) => r.url.path == '/manage/gifts').body), {
        'message': 'For everyone',
        'pulls': 1,
        'stars': 0,
      });
    });

    test("loads another player's progress totals", () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();

      final other = admin.otherPlayers.first;
      final progress = await admin.playerProgress(other);
      final request = backend.requests.last;
      expect(request.url.path, '/servers/123456/seats/1/progress');
      expect(progress.keys, Rarity.values);
      final total = progress.values.fold(Progress.empty, (a, b) => a + b);
      expect(total.inPool, admin.pool.length);
      expect(total.collected, 0, reason: 'nobody plays that seat');
    });

    test('pulls spend tickets and add copies to the collection', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      expect(admin.phase, GamePhase.daily);
      expect(admin.gachaStatus.beginnerPullsLeft, 10);

      // The fake hands out the pool in order: Basic, Knight, A legend, …
      backend
        ..slow = true
        ..mostInFlight = 0;
      bool achievementsLoaded() => backend.requests.last.url.path == '/servers/123456/achievements';
      final outcomes = await admin.pull(4);
      expect(
        achievementsLoaded(),
        isFalse,
        reason: 'the reveal starts while achievements still load',
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(achievementsLoaded(), isTrue);
      backend.slow = false;
      final pull = backend.requests.lastWhere((r) => r.method == 'POST');
      expect(pull.url.path, '/servers/123456/pulls');
      expect(jsonDecode(pull.body), {'count': 4, 'banner': 'standard'});
      expect(outcomes.map((o) => o.card.title), ['Basic', 'Knight', 'A legend', 'Basic']);
      expect(outcomes.map((o) => o.copies), [2, 2, 2, 3]);
      expect(outcomes.every((o) => !o.isNew), isTrue, reason: 'you own your setup drawings');
      expect(admin.tickets, 6);
      expect(admin.gachaStatus.totalPulls, 4);
      final basic = admin.collection.firstWhere((o) => o.card.title == 'Basic');
      expect(basic.copies, 3);
      expect(basic.upgradePoints, 2);
      expect(basic.nextUpgradeCost, 1);

      await expectLater(
        admin.pull(10),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Not enough pulls')),
      );
      expect(admin.tickets, 6);
      await expectLater(
        admin.pull(1, banner: GachaBanner.weekly),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
        reason: 'the weekly banner opens with the first finale',
      );
      expect(backend.bannersPulled.last, 'weekly');
      expect(admin.tickets, 6);

      // Every first upgrade costs a single duplicate, the next ones more.
      expect(admin.upgradesAvailable, 3, reason: 'the basic, the knight and the legend');
      await admin.unlockNextUpgrade(basic);
      expect(
        backend.requests.last.url.path,
        '/servers/123456/collection/${basic.card.id}/upgrades',
      );
      expect(basic.unlocked, [UpgradeEffect.shadow]);
      expect(basic.upgradePoints, 1);
      expect(basic.nextUpgradeCost, 2);
      expect(admin.canUpgrade(basic), isFalse, reason: 'no unlocking on credit outside the mockup');
      expect(admin.upgradesAvailable, 2);

      final knight = admin.collection.firstWhere((o) => o.card.title == 'Knight');
      await admin.unlockNextUpgrade(knight);
      await expectLater(
        admin.unlockNextUpgrade(knight),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'You need 1 more duplicate to unlock this',
          ),
        ),
      );
    });

    test('a speed mode session: a short setup and days on timers', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], speed: true);
      expect((jsonDecode(backend.requests.last.body) as Map)['mode'], 'speed');
      expect(admin.server.isSpeed, isTrue);
      final friends = await everyoneJoins();
      await admin.refreshServer();
      await admin.startSetup();
      expect(admin.server.setupEndsAt, DateTime.parse(FakeBackend.speedEndsAt));
      expect(
        [for (final a in admin.assignments) a.prompt],
        [SetupPrompt.basic, SetupPrompt.legend],
      );
      for (final player in [admin, ...friends]) {
        await player.refreshServer();
        await drawAll(player);
        await player.launch();
      }
      await admin.refreshServer();
      expect(admin.phase, GamePhase.daily);
      expect(admin.dayEndsAt, DateTime.parse(FakeBackend.speedEndsAt));
      expect((admin.canEndDay, admin.canAdvanceDay), (true, true));
      expect(admin.promptsToday, isTrue);
      for (var day = 1; day < 4; day++) {
        await admin.advanceDay();
      }
      expect(admin.day, 4);
      expect(admin.promptsToday, isFalse, reason: 'prompts on the first three days only');
      expect(admin.yourPrompt, isNull);
      expect(admin.sessionOver, isFalse);
      final requests = backend.requests.length;
      expect(await admin.winRates(), isNull, reason: 'speed mode has no win rates');
      expect(await admin.playerStats(StatPeriod.week), isNull, reason: 'nor player stats');
      expect(backend.requests, hasLength(requests), reason: 'without asking');
    });

    test('polling a day asks for today only, and reloads the rest once the day moves on', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      final sam = await signedUp('sam', 'Sam');
      final preview = await sam.previewServer('123456');
      await sam.joinServer(preview, preview.players[1]);
      await admin.refreshServer();
      await admin.startSetup();
      await sam.refreshServer();
      for (final player in [admin, sam]) {
        await drawAll(player);
        await player.launch();
      }
      await pumpEventQueue();
      var notified = 0;
      sam.addListener(() => notified++);
      List<String> polled() {
        // Other servers refresh on their own, now and then.
        final paths = [
          for (final r in backend.requests)
            if (r.url.path != '/servers/mine') r.url.path,
        ];
        backend.requests.clear();
        return paths;
      }

      polled();
      // Nothing new: one request, and nobody hears of it.
      await sam.pollDay();
      expect(polled(), ['/servers/123456/today']);
      expect(notified, 0);

      // An action answers with today and your pulls and stars; polling
      // today right after brings nothing new.
      await sam.submitPrompt('Title', sam.server.players[2]);
      notified = 0;
      polled();
      await sam.pollDay();
      expect(polled(), ['/servers/123456/today']);
      expect(notified, 0);

      // Someone ended their day: today alone changes.
      await admin.endDay();
      polled();
      await sam.pollDay();
      expect(polled(), ['/servers/123456/today']);
      expect(sam.dayEnded, {admin.you.id});
      expect(notified, 1);

      // A new day: everything reloads.
      await admin.advanceDay();
      polled();
      await sam.pollDay();
      expect(sam.day, 2);
      expect(
        polled(),
        containsAll([
          '/servers/123456/pool',
          '/servers/123456/collection',
          '/servers/123456/gacha',
        ]),
      );
      expect(notified, 2);
    });

    test(
      'past midnight, a drawing counts for its own day and nothing else for the new one',
      () async {
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        final sam = await signedUp('sam', 'Sam');
        final preview = await sam.previewServer('123456');
        await sam.joinServer(preview, preview.players[1]);
        await admin.refreshServer();
        await admin.startSetup();
        await sam.refreshServer();
        for (final player in [admin, sam]) {
          await drawAll(player);
          await player.launch();
        }
        await admin.refreshServer();
        await admin.submitPrompt('Day one', admin.server.players[2]);
        await admin.advanceDay();
        await admin.submitPrompt('Day two', admin.server.players[3]);
        await sam.refreshDay();
        expect((sam.day, sam.promptToDraw!.title), (2, 'Day one'));

        // Midnight passes while Sam draws.
        backend.days['123456'] = 3;
        backend.justPastMidnight = true;
        await expectLater(sam.retryChallenger(day: 2), throwsA(isA<DayOver>()));
        expect(sam.day, 3, reason: 'moved on to the new day');
        backend.requests.clear();
        await sam.submitChallenger(doodle, day: 2);
        final put = backend.requests.firstWhere((r) => r.method == 'PUT');
        expect(put.url.queryParameters, {'day': '2'});
        final drawn = sam.challengers.single.card;
        expect((drawn.title, drawn.day), ('Day one', 2));
        expect((sam.day, sam.challengerDrawn), (3, false));
        expect(sam.promptToDraw!.title, 'Day two', reason: "today's is still to draw");

        // Anything else of the day before is refused, and the new day loads.
        backend.days['123456'] = 4;
        await expectLater(
          sam.submitPrompt('Late', sam.server.players[2]),
          throwsA(isA<DayOver>().having((e) => '$e', 'message', contains('new day'))),
        );
        expect((sam.day, sam.yourPrompt), (4, null));

        // And the drawing too, once it's too late.
        backend.days['123456'] = 5;
        backend.justPastMidnight = false;
        await expectLater(sam.submitChallenger(doodle, day: 4), throwsA(isA<DayOver>()));
        expect((sam.day, sam.challengers.length), (5, 1));
      },
    );

    test('the daily loop: prompts, challengers and ending the day', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      final sam = await signedUp('sam', 'Sam');
      final preview = await sam.previewServer('123456');
      await sam.joinServer(preview, preview.players[1]);
      await admin.refreshServer();
      await admin.startSetup();
      await sam.refreshServer();
      for (final player in [admin, sam]) {
        await drawAll(player);
        await player.launch();
      }
      await admin.refreshServer();
      expect(admin.phase, GamePhase.daily);
      expect((admin.canEndDay, admin.canAdvanceDay), (true, true));
      expect(
        (sam.canEndDay, sam.canAdvanceDay),
        (true, false),
        reason: 'only the admin skips ahead',
      );

      expect(admin.promptHint, 'a challenger on a snow day');
      expect(admin.leastPicked, isEmpty);
      backend.leastPicked['123456'] = [0, 3];
      await admin.refreshDay();
      expect(admin.leastPicked, {admin.server.players[3]}, reason: 'never yourself');
      backend.leastPicked.remove('123456');
      await admin.refreshDay();
      final starsBefore = admin.stars;
      backend.requests.clear();
      await admin.submitPrompt('  The Owl King ', admin.server.players[2]);
      expect(gachaAsked(), isFalse, reason: 'the stars come with the answer');
      final prompt = backend.requests.lastWhere(
        (r) => r.url.path == '/servers/123456/today/prompt',
      );
      expect((jsonDecode(prompt.body) as Map)['subject_position'], 2);
      expect(
        admin.stars,
        starsBefore + StarRewards.prompt,
        reason: "the title's stars show right away",
      );
      expect(admin.yourPrompt!.subject.name, 'Robin');
      expect(admin.yourPrompt!.title, 'The Owl King');
      expect(admin.yourPrompt!.theme, DailyTheme.snow);

      await admin.endDay();
      expect(admin.dayEnded, {admin.you.id});
      expect(admin.day, 1, reason: 'Sam is still playing');
      await sam.refreshDay();
      expect(sam.dayEnded, {admin.you.id});
      await sam.endDay();
      expect(sam.day, 2);
      expect(sam.dayEnded, isEmpty);

      final toDraw = sam.promptToDraw!;
      expect((toDraw.title, toDraw.author.name, toDraw.premade), ('The Owl King', 'Alex', false));
      expect(
        toDraw.question,
        'Who is a challenger on a snow day?',
        reason: "the description Alex got",
      );
      await admin.refreshDay();
      expect(admin.promptToDraw!.premade, isTrue, reason: 'Sam wrote nothing');
      expect(admin.promptToDraw!.hint, isNull);

      // Drawing it again costs stars: 1, then 2.
      await sam.refreshServer();
      expect((sam.challengerRetries, sam.challengerRetryStars, sam.stars), (0, 1, 0));
      await expectLater(
        sam.retryChallenger(),
        throwsA(isA<ApiException>()),
        reason: 'no stars yet',
      );
      for (final seat in backend.servers['123456']!.seats) {
        if (seat['player'] case final String player) backend.arenaStars[('123456', player)] = 3;
      }
      await sam.refreshServer();
      final stars = sam.stars;
      await sam.retryChallenger();
      expect((sam.challengerRetries, sam.challengerRetryStars, sam.stars), (1, 2, stars - 1));
      expect(sam.promptToDraw!.title, 'The Owl King', reason: 'the same prompt');

      await sam.submitChallenger(doodle);
      expect(sam.challengerRetryStars, isNull, reason: 'sent: no more retries');
      await expectLater(sam.retryChallenger(), throwsA(isA<ApiException>()));
      expect(sam.yourChallenger!.title, 'The Owl King');
      expect(sam.yourChallenger!.rarity, Rarity.hero);
      expect(sam.yourChallenger!.sketch, same(doodle));
      expect(sam.challengerDrawn, isTrue);
      expect(
        sam.pool,
        isNot(contains(sam.yourChallenger)),
        reason: 'challengers stay out of the gacha pool',
      );
      expect(sam.challengers.single.card.id, sam.yourChallenger!.id);
      expect((sam.challengers.single.fights, sam.challengers.single.winRate), (0, null));
      await admin.refreshDay();
      expect(admin.challengers, isEmpty, reason: 'Alex has not encountered it');
      expect(sam.tickets, 11, reason: 'a challenger earns a pull');

      await admin.advanceDay();
      expect(admin.day, 3);
      await expectLater(sam.advanceDay(), throwsA(isA<ApiException>()));

      // The free hurry: once a day, a surprise for the target's drawing
      // tomorrow.
      await sam.refreshDay();
      expect(
        await admin.sendHurry(
          sam.server.players[1].copyWith(isYou: false),
          message: ' Tick tock ⏰ ',
        ),
        isTrue,
      );
      expect(admin.hurrySentTo!.name, 'Sam');
      expect(admin.hurryMessage, 'Tick tock ⏰');
      expect(await admin.sendHurry(admin.server.players[1]), isFalse, reason: 'once a day');
      await sam.refreshDay();
      expect(sam.incomingHurries, isEmpty, reason: 'it hits tomorrow');
      await admin.advanceDay();
      await sam.refreshDay();
      expect(admin.hurrySentTo, isNull, reason: 'a new day, a new hurry');
      expect(sam.incomingHurries.single.by, 'Alex');
      expect(sam.incomingHurries.single.left, const Duration(seconds: 39));
      expect(sam.incomingHurries.single.message, 'Tick tock ⏰');
      expect(admin.hurryMessage, isNull);
      expect(admin.incomingHurries, isEmpty);
    });

    test('boosts on day 3, fights decided on day 4 and the results on day 5', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      final sam = await signedUp('sam', 'Sam');
      final robin = await signedUp('robin', 'Robin');
      for (final (i, player) in [sam, robin].indexed) {
        final preview = await player.previewServer('123456');
        await player.joinServer(preview, preview.players[i + 1]);
      }
      await admin.refreshServer();
      await admin.startSetup();
      final players = [admin, sam, robin];
      for (final player in players) {
        await player.refreshServer();
        await drawAll(player);
        await player.launch();
      }
      Future<void> nextDay() async {
        await admin.advanceDay();
        for (final player in [sam, robin]) {
          await player.refreshDay();
        }
      }

      await nextDay();
      for (final player in players) {
        await player.submitChallenger(doodle);
      }
      await nextDay();

      // Day 3: Robin boosts Sam's challenger, which Alex fights tomorrow;
      // Alex and Sam may boost Robin's.
      expect(admin.fightChallenger, isNull);
      expect(admin.boostTargets.single.challenger.artist, 'Robin');
      expect(sam.boostTargets.single.challenger.artist, 'Robin');
      final target = robin.boostTargets.single;
      final samsChallenger = target.challenger.id;
      expect((target.challenger.artist, target.stars), ('Sam', 0));
      expect((robin.canBoost, robin.boostStarsLeft), (true, 3));
      expect(robin.boostBalance, isNull, reason: 'the first week has the base stars');
      backend.boostBalances[robin.server.code] = api.BoostBalanceResponse(
        fromDay: -6,
        toDay: 0,
        fights: 10,
        heroWins: 9,
        minFights: 6,
        previousStars: 3,
        step: 2,
        stars: 5,
      );
      backend.boostNextWeek.add(robin.server.code);
      await robin.refreshDay();
      expect((robin.boostStars, robin.boostStarsLeft), (5, 5));
      expect((robin.boostBalance!.heroPercent, robin.boostBalance!.change), (90, 2));
      expect(robin.boostNextWeek, isTrue, reason: "on Sunday, next week's stars");
      backend.boostBalances.clear();
      backend.boostNextWeek.clear();
      await robin.refreshDay();
      expect(robin.boostNextWeek, isFalse);
      expect(robin.challengers.map((c) => c.card.id), isNot(contains(samsChallenger)));
      await robin.setBoosts({samsChallenger: 2});
      final put = backend.requests.lastWhere((r) => r.method == 'PUT');
      expect(put.url.path, '/servers/123456/today/boosts');
      expect(jsonDecode(put.body), {
        'boosts': [
          {'challenger_id': samsChallenger, 'stars': 2},
        ],
      });
      expect(robin.boostTargets.single.stars, 2);
      expect((robin.canBoost, robin.boostStarsLeft), (true, 1));
      expect(
        robin.challengers.map((c) => c.card.id),
        isNot(contains(samsChallenger)),
        reason: 'only the ones drawn',
      );
      // Challengers drawn today are fought on day 5.
      backend.requests.clear();
      for (final player in players) {
        await player.submitChallenger(doodle);
      }
      expect(gachaAsked(), isFalse, reason: 'the pull and stars come with the drawing');

      // Day 4: Alex sends two fighters against Sam's challenger, decided
      // right away against its 3 + 2 stars, each side with its win rate
      // extra stars.
      await nextDay();
      expect(admin.fightChallenger!.id, samsChallenger);
      backend.extraStars['fight-4-0'] = (challenger: 1, fighters: [2, 0]);
      final starsBefore = admin.stars;
      backend
        ..slow = true
        ..mostInFlight = 0;
      backend.requests.clear();
      await admin.submitFighters(admin.collection.take(2).toList());
      backend.slow = false;
      expect(
        backend.mostInFlight,
        greaterThanOrEqualTo(2),
        reason: 'challengers and achievements together',
      );
      expect(gachaAsked(), isFalse, reason: 'the pull and stars come with the fight');
      final fighters = backend.requests.lastWhere((r) => r.method == 'PUT');
      expect(fighters.url.path, '/servers/123456/today/fighters');
      expect((jsonDecode(fighters.body) as Map)['character_ids'], hasLength(2));
      final fight = admin.yourFight!;
      expect(fight.fighters, hasLength(2));
      expect((fight.boostStars, fight.challengerStars), (2, 5));
      expect([for (final f in fight.fighters) f.extraStars], [2, 0]);
      expect((fight.fighterExtraStars, fight.challengerExtraStars), (2, 1));
      expect((fight.fighterTotal, fight.challengerTotal), (fight.fighterStars + 2, 6));
      expect(fight.fightersWin, fight.fighterStars + 2 > 6);
      // A win earns a pull and the challenger's stars, sent with the fight.
      expect(admin.stars - starsBefore, fight.fightersWin ? 5 : 0);
      expect(
        admin.challengers.map((c) => c.card.id),
        isNot(contains(samsChallenger)),
        reason: 'only the ones drawn',
      );
      // Today's fighters rest from tomorrow on: a day more.
      expect(admin.restDays, {
        for (final o in admin.collection.take(2)) o.card.id: o.card.rarity.restDays + 1,
      });
      // The first win is an achievement, its 5 stars to collect once.
      final firstWin = admin.achievements.firstWhere((a) => a.key == 'wins:1');
      expect((firstWin.kind, firstWin.goal, firstWin.stars), (AchievementKind.wins, 1, 5));
      expect(firstWin.collectable, fight.fightersWin);
      expect(admin.achievementsToCollect, fight.fightersWin ? 1 : 0);
      if (fight.fightersWin) {
        final before = admin.stars;
        backend.requests.clear();
        await admin.collectAchievement(firstWin);
        expect(gachaAsked(), isFalse);
        expect(
          backend.requests.lastWhere((r) => r.method == 'POST').url.path,
          '/servers/123456/achievements/wins:1/collect',
        );
        expect(admin.stars, before + 5);
        expect(admin.achievements.firstWhere((a) => a.key == 'wins:1').collected, isTrue);
        expect(admin.achievementsToCollect, 0);
      }

      // Robin gives up instead, against a challenger of 16 stars: the
      // challenger wins, and Robin still gets the pull, without its stars.
      await robin.refreshDay();
      final robinsChallenger = robin.fightChallenger!;
      backend.boosts[('123456', 3, 99)] = {
        robinsChallenger.id: 13 - backend.boostsOn(robinsChallenger.id),
      };
      final (robinTickets, robinStars) = (robin.tickets, robin.stars);
      expect(robin.canSurrender, isTrue);
      backend.requests.clear();
      await robin.surrender();
      expect(gachaAsked(), isFalse, reason: 'the pull comes with the answer');
      expect(
        backend.requests.lastWhere((r) => r.method == 'POST').url.path,
        '/servers/123456/today/surrender',
      );
      final givenUp = robin.yourFight!;
      expect((givenUp.surrendered, givenUp.unwinnable, givenUp.fightersWin), (true, true, false));
      expect(givenUp.fighters, isEmpty);
      expect(givenUp.challengerTotal, 16);
      expect((robin.tickets, robin.stars), (robinTickets + 1, robinStars));
      expect(robin.canSurrender, isFalse, reason: 'once a day');
      await expectLater(robin.surrender(), throwsA(isA<ApiException>()));

      // Day 5: Alex's two fighters rest, by their rarity.
      await nextDay();
      final rested = {for (final o in admin.collection.take(2)) o.card.id: o.card.rarity.restDays};
      expect(admin.restDays, rested);
      expect(admin.availableFighters, hasLength(admin.collection.length - 2));
      // Sam drew it: its record, and if it won, Sam collects its 5 stars, once.
      await sam.refreshDay();
      final sams = sam.challengers.firstWhere((c) => c.card.id == samsChallenger);
      expect((sams.fights, sams.wins), (1, fight.fightersWin ? 0 : 1));
      expect(sams.starsToCollect, fight.fightersWin ? 0 : 5);
      if (!fight.fightersWin) {
        final before = sam.stars;
        backend.requests.clear();
        await sam.collectChallengerStars(sams);
        expect(gachaAsked(), isFalse);
        expect(sam.stars, before + 5);
        final collected = sam.challengers.firstWhere((c) => c.card.id == samsChallenger);
        expect((collected.starsToCollect, collected.starsCollected), (0, 5));
      }
      await expectLater(
        admin.collectChallengerStars(sams),
        throwsA(isA<ApiException>()),
        reason: 'not its artist',
      );

      // Short of pulls, Alex's pull tops them up with ten stars each.
      while (admin.tickets > 0) {
        await admin.pull(min(admin.tickets, 10));
      }
      final stars = admin.stars;
      expect(stars, greaterThanOrEqualTo(10));
      expect(admin.pullsToBuy(1), 1);
      await expectLater(admin.pull(1), throwsA(isA<ApiException>()), reason: 'only when asked');
      await admin.pull(1, topUp: true);
      final pull = backend.requests.lastWhere((r) => r.url.path == '/servers/123456/pulls');
      expect(jsonDecode(pull.body), {'count': 1, 'banner': 'standard', 'top_up': true});
      expect((admin.tickets, admin.stars), (0, stars - 10));

      // Day 4's fights replay for everyone, on the day's calendar date.
      final days = await sam.fightDays();
      expect(backend.requests.last.url.path, '/servers/123456/fights');
      expect([for (final d in days) (d.day, d.date)], [(4, DateTime.utc(2026, 10, 8))]);
      final replays = await sam.fightsOn(4);
      expect(backend.requests.last.url.path, '/servers/123456/fights/4');
      expect(replays.single.id, fight.id);
      expect(replays.single.owner.name, 'Alex');
      expect(replays.single.fightersWin, fight.fightersWin);

      // Last week's breakdown, once the week is over: all of Alex's fights,
      // won or lost, and who hurried them, without messages.
      final alex = sam.server.players.firstWhere((p) => p.name == 'Alex');
      expect(await sam.playerWeek(alex), isNull, reason: 'before the first week is over');
      backend.receivedHurries[('123456', 0)] = [(5, 1, 'Go go'), (5, 2, null), (6, 1, null)];
      backend.days['123456'] = 8;
      await sam.refreshDay();
      final week = (await sam.playerWeek(alex))!;
      expect(backend.requests.last.url.path, '/servers/123456/player-stats/last-week/0');
      expect((week.player.name, week.fromDay, week.toDay), ('Alex', 1, 7));
      expect(
        [for (final f in week.fights) (f.id, f.fightersWin, f.byChance)],
        [(fight.id, fight.fightersWin, false)],
      );
      expect(week.countedFights.length, fight.fightersWin ? 1 : 0);
      expect(
        [for (final h in week.hurries) (h.day, h.date, h.sender.name)],
        [
          (5, DateTime.utc(2026, 10, 9), 'Sam'),
          (5, DateTime.utc(2026, 10, 9), 'Robin'),
          (6, DateTime.utc(2026, 10, 10), 'Sam'),
        ],
      );

      // Your Addict streak, for the account menu, once asked.
      expect(sam.addictStreak, isNull);
      backend.addictStreaks['123456'] = api.StreakResponse(
        current: 4,
        longest: 6,
        startsOverOn: '2026-11-02',
      );
      await sam.refreshAddictStreak();
      expect(backend.requests.last.url.path, '/servers/123456/player-stats/streak');
      expect(
        (sam.addictStreak!.current, sam.addictStreak!.longest, sam.addictStreak!.startsOverOn),
        (4, 6, DateTime.utc(2026, 11, 2)),
      );

      // On a new device, the game's drawings download all at once, each
      // once, rather than one after another as the answers are read.
      store = FakeSketchStore();
      backend
        ..slow = true
        ..requests.clear();
      final device = await signedUpAgain('robin');
      expect(backend.sketchesStartedLate, 0);
      // Day 4's fights bring drawings of their own (the challenger Robin gave
      // up against): all at once too.
      backend.sketchesDownloaded = 0;
      await device.fightsOn(4);
      backend.slow = false;
      final sketches = backend.sketchDownloads;
      expect(sketches.toSet(), hasLength(sketches.length), reason: 'each once');
      expect(device.challengers, isNotEmpty, reason: 'drawings beyond the pool too');
      expect(backend.sketchesStartedLate, 0);
    });

    test('the campaign, for every player: its worlds, a fight and a retry', () async {
      admin = await signedUpAgain('alex');
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      expect(admin.hasCampaign, isTrue);
      expect(await admin.campaignWorlds(), isEmpty);
      expect(backend.requests.last.url.path, '/servers/123456/campaign');

      final [a, b, c, ...] = [for (final d in backend.drawings.values) d.character];
      final ids = [
        for (final x in [a, b, c]) x.id,
      ];
      api.RankedChallenger ranked(api.CharacterResponse character, int stars) =>
          api.RankedChallenger(
            character: character,
            stars: stars,
            fights: 1,
            wins: 0,
            place: 1,
            heroRarity: null,
            promptAuthorPosition: null,
          );
      final fightJson = api.CampaignFightResponse(
        challengerIds: [ids[1], ids[2]],
        fighters: [
          api.CampaignFighter(character: a, element: null, extraStars: 1, abilityStars: -1),
        ],
        challengerExtraStars: 2,
        bossAbilityStars: 3,
        fightersWin: false,
      );
      api.CampaignWorldResponse world({
        List<api.CampaignFightResponse> attempt = const [],
        bool cleared = false,
        List<String> medals = const [],
      }) => api.CampaignWorldResponse(
        week: 7,
        name: 'The Duchy of Lost Socks',
        presenter: c,
        challengers: [
          api.CampaignChallenger(ranked: ranked(a, 4), rating: 3.0, arenaStars: 1),
          api.CampaignChallenger(ranked: ranked(b, 3), rating: null, arenaStars: 0),
          api.CampaignChallenger(ranked: ranked(c, 5), rating: null, arenaStars: 0),
        ],
        winRates: [
          api.WinRate(
            playerPosition: 1,
            againstPosition: 2,
            matchups: 4,
            wins: 4,
            voters: 3,
            winsNeeded: 4,
            extraStars: 1,
          ),
        ],
        stages: [
          api.CampaignStageResponse(
            number: 1,
            theme: 'volcano',
            name: 'Mount Burnt Toast',
            fights: [
              [ids[0]],
              [ids[1], ids[2]],
            ],
            ability: 'giant_slayer',
            twist: 'lone_wolf',
            heroPar: 5,
            cleared: cleared,
            medals: medals,
            attempt: attempt,
            support: null,
          ),
        ],
      );
      backend.campaign['123456'] = api.CampaignResponse(worlds: [world()], sharedHero: null);
      final [parsed] = await admin.campaignWorlds();
      expect(
        (parsed.week, parsed.number, parsed.name),
        (7, admin.weekOf(7), 'The Duchy of Lost Socks'),
      );
      final presenter = parsed.presenter!;
      expect(presenter.id, ids[2], reason: "the week's first Arena winner");
      expect(
        parsed.title,
        '${presenter.subject} presents: The Duchy of Lost Socks with ${presenter.title}',
      );
      final stage = parsed.stages.single;
      expect(
        (stage.theme, stage.name, stage.ability, stage.twist, stage.heroPar),
        (
          DailyTheme.volcano,
          'Mount Burnt Toast',
          CampaignAbility.giantSlayer,
          CampaignTwist.loneWolf,
          5,
        ),
      );
      expect([for (final f in stage.fights) f.stars], [4 + 1, 3 + 5]);
      expect(stage.fights.first.lead.rating, 3.0);
      expect(parsed.winRates.extraStars('Sam', 'Robin'), 1);
      expect(parsed.progressOf(stage).attempt, isEmpty);

      backend.campaignFights['123456'] = api.CampaignFightResult(
        world: world(attempt: [fightJson]),
        fight: fightJson,
        cleared: false,
        pulls: 0,
        cardPack: true,
        tickets: 7,
        stars: 12,
      );
      final hero = admin.collection.first;
      final result = await admin.campaignFight(parsed, stage, [hero]);
      final post = backend.requests.last;
      expect(post.url.path, '/servers/123456/campaign/7/stages/1/fights');
      expect(jsonDecode(post.body), {
        'fighter_ids': [hero.card.id],
      });
      expect(
        (admin.tickets, admin.stars),
        (7, 12),
        reason: "the pulls and stars you have after it",
      );
      expect(result.cardPack, isTrue);
      final fight = result.fight;
      expect(fight.challenger.id, ids[1]);
      expect([for (final c in fight.companions) c.id], [ids[2]]);
      expect((fight.campaign, fight.challengerTotal), (true, 3 + 5 + 2 + 3));
      expect((fight.fighters.single.extraStars, fight.fighters.single.abilityStars), (1, -1));
      expect(
        result.world.progressOf(result.world.stages.single).attempt.single.challenger.id,
        ids[1],
      );

      backend.campaignRetries['123456'] = world(cleared: true, medals: ['thrifty']);
      final after = await admin.campaignRetry(parsed, stage);
      expect(backend.requests.last.url.path, '/servers/123456/campaign/7/stages/1/retry');
      final progress = after.progressOf(after.stages.single);
      expect(progress.cleared, isTrue);
      expect(progress.medals, {CampaignMedal.thrifty});
      expect(progress.attempt, isEmpty);
    });

    test(
      'the Trading Post: its status with the day, your cards, a pack and the calls to arms',
      () async {
        backend.tradingPostStatus['123456'] = api.TradingPostStatus(
          opensOn: 22,
          open: true,
          packReady: true,
          packs: 3,
          packWeek: 7,
          packWeeks: [7, 7, 7],
          medalPacks: 1,
          nextCallsWeek: 14,
          nextCallsOn: 29,
        );
        admin = await signedUpAgain('alex');
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        await admin.startSetup();
        await drawAll(admin);
        await admin.launch();
        const status = TradingPostStatus(
          opensOn: 22,
          open: true,
          packs: 3,
          packWeek: 7,
          packWeeks: [7, 7, 7],
          medalPacks: 1,
          nextCallsWeek: 14,
          nextCallsOn: 29,
        );
        expect(admin.tradingPost, status, reason: 'for everyone');

        final [a, b, ...] = [for (final d in backend.drawings.values) d.character];
        api.TradingCardResponse card(
          String id,
          api.CharacterResponse character,
          String role,
          int stars,
          String rarity,
        ) => api.TradingCardResponse(
          id: id,
          character: character,
          week: 7,
          day: 22,
          role: role,
          stars: stars,
          rarity: rarity,
          theme: 'forest',
          season: 2,
          number: stars,
          boostStars: stars - 3,
          arenaStars: 0,
        );
        backend.tradingPost['123456'] = api.TradingPostResponse(
          status: api.TradingPostStatus(opensOn: 22, open: true, packReady: true),
        );
        expect((await admin.tradingPostCards()).cards, isEmpty);
        expect(backend.requests.last.url.path, '/servers/123456/trading-post');

        final opened = [card('c1', a, 'boss', 11, 'boss'), card('c2', b, 'dud', 3, 'dud')];
        backend.tradingPostPacks['123456'] = api.TradingPostResponse(
          status: api.TradingPostStatus(opensOn: 22, open: true, packReady: false),
          cards: opened,
          opened: opened,
        );
        final cards = await admin.openCardPack();
        final post = backend.requests.last;
        expect((post.method, post.url.path), ('POST', '/servers/123456/trading-post/pack'));
        expect(cards.opened, hasLength(2));
        final [boss, dud] = cards.opened;
        expect(
          (boss.card.id, boss.role, boss.stars, boss.rarity, boss.week),
          (a.id, CardRole.boss, 11, CardRarity.boss, 7),
        );
        expect((boss.label, boss.starParts), ('#2-11', const ChallengerStars(boost: 8)));
        expect((dud.role, dud.rarity), (CardRole.dud, CardRarity.dud));
        expect(admin.tradingPost!.packReady, isFalse, reason: 'the hub knows too');

        // A call to arms, and answering it with an army.
        final call = api.CallToArmsResponse(
          id: 'call-1',
          hero: b,
          heroStars: 2,
          week: 7,
          size: 2,
          target: 12,
          wanted: [
            api.WantedCardResponse(
              character: a,
              role: 'boss',
              stars: 11,
              rarity: 'boss',
              theme: 'forest',
            ),
          ],
          orders: [
            api.ArmyOrderResponse(kind: 'kin', positions: [b.subjectPosition]),
            api.ArmyOrderResponse(kind: 'many-faces', count: 2),
          ],
          owned: false,
        );
        backend.tradingPost['123456'] = api.TradingPostResponse(
          status: api.TradingPostStatus(opensOn: 22, open: true, packReady: false),
          cards: opened,
          calls: [call],
        );
        final [called] = (await admin.tradingPostCards()).calls;
        expect(
          (called.id, called.hero.id, called.heroStars, called.size, called.target),
          ('call-1', b.id, 2, 2, 12),
        );
        expect(called.wanted.single.card.id, a.id);
        expect(called.wanted.single.theme, DailyTheme.forest);
        expect(
          [for (final o in called.orders) (o.kind, o.count)],
          [(ArmyOrderKind.kin, 0), (ArmyOrderKind.manyFaces, 2)],
        );
        expect(called.orders.first.players, [
          called.hero.subject,
        ], reason: 'positions become names');

        final copies = admin.collection.where((o) => o.card.id == b.id).firstOrNull?.copies ?? 0;
        backend.tradingPostArmies['123456'] = api.TradingPostResponse(
          status: api.TradingPostStatus(opensOn: 22, open: true, packReady: false),
          cards: const [],
          calls: const [],
          recruited: b,
        );
        final sent = await admin.sendArmy(called, cards.opened);
        final request = backend.requests.last;
        expect(
          (request.method, request.url.path),
          ('POST', '/servers/123456/trading-post/calls/call-1/army'),
        );
        expect(jsonDecode(request.body), {
          'card_ids': ['c1', 'c2'],
        });
        expect(sent.recruited?.id, b.id);
        expect(sent.cards, isEmpty, reason: 'used up');
        expect(sent.calls, isEmpty, reason: 'answered: no longer listed');
        expect(
          admin.collection.firstWhere((o) => o.card.id == b.id).copies,
          copies + 1,
          reason: 'the hero joins you',
        );

        // Trades: positions become players, the wanted card an album
        // entry, and the trades you can accept count for the notification
        // board.
        final robin = admin.server.players.firstWhere((p) => p.name == 'Robin');
        final robinPosition = int.parse(robin.id.substring('seat-'.length));
        final wanted = api.AlbumEntryResponse(
          season: 1,
          number: 4,
          id: b.id,
          kind: 'card',
          day: 9,
          week: 7,
          subjectPosition: b.subjectPosition,
          artistPosition: b.artistPosition,
          title: b.title,
          copies: 0,
          role: 'dud',
          stars: 3,
          rarity: 'dud',
        );
        final expires = DateTime.utc(2026, 10, 27, 9);
        backend.trades['123456'] = api.TradesResponse(
          tradesLeft: 2,
          trades: [
            api.TradeResponse(
              id: 'trade-1',
              senderPosition: robinPosition,
              mine: false,
              offered: opened.first,
              wanted: wanted,
              status: 'open',
              expiresAt: expires,
              canAccept: true,
            ),
            api.TradeResponse(
              id: 'trade-2',
              senderPosition: robinPosition,
              mine: false,
              offered: opened.last,
              wanted: wanted,
              status: 'accepted',
              expiresAt: expires,
              receiverPosition: robinPosition,
              received: opened.first,
              answeredDay: 22,
            ),
          ],
          cards: [opened.last],
          accepted: [
            api.AcceptedTradeResponse(
              id: 'trade-0',
              receiverPosition: robinPosition,
              gave: 'Pirate Toad',
              got: 'Moon Cat',
            ),
          ],
        );
        final board = await admin.trades();
        expect(backend.requests.last.url.path, '/servers/123456/trading-post/trades');
        expect(board.tradesLeft, 2);
        final [open, accepted] = board.trades;
        expect((open.owner.name, open.mine, open.status), ('Robin', false, TradeStatus.open));
        expect((open.offered.id, open.wanted.id, open.wanted.owned), ('c1', b.id, false));
        expect(open.wanted.label, '#1-4');
        expect((open.expiresAt, open.canAccept), (expires, true));
        expect((accepted.receiver?.name, accepted.received?.id), ('Robin', 'c1'));
        expect(accepted.answeredDay, 22);
        expect(board.forYou, [open]);
        expect(board.lately, [accepted]);
        expect(board.cards.single.id, 'c2');
        expect(admin.tradingPost!.tradeOffers, 1, reason: 'for the notification board');
        final told = admin.tradingPost!.acceptedTrades.single;
        expect(
          (told.id, told.receiver.name, told.gave, told.got),
          ('trade-0', 'Robin', 'Pirate Toad', 'Moon Cat'),
        );
        await admin.seeTrades([told]);
        final seen = backend.requests.last;
        expect((seen.method, seen.url.path), ('POST', '/servers/123456/trading-post/trades/seen'));
        expect(jsonDecode(seen.body), {
          'trade_ids': ['trade-0'],
        });
        expect(admin.tradingPost!.acceptedTrades, isEmpty);

        await admin.offerTrade(board.cards.single, open.wanted);
        final put = backend.requests.last;
        expect((put.method, put.url.path), ('POST', '/servers/123456/trading-post/trades'));
        expect(jsonDecode(put.body), {'card_id': 'c2', 'wanted_id': b.id});
        final before = admin.stars;
        backend.trades['123456']!.stars = 1;
        await admin.answerTrade(open, TradeAnswer.accept);
        expect(admin.stars, before + 1, reason: 'the star for accepting');
        backend.trades['123456']!.stars = 0;
        final accept = backend.requests.last;
        expect(
          (accept.method, accept.url.path),
          ('POST', '/servers/123456/trading-post/trades/trade-1/accept'),
        );
        await admin.answerTrade(open, TradeAnswer.renew);
        expect(backend.requests.last.url.path, '/servers/123456/trading-post/trades/trade-1/renew');

        // The album: your cards with their drawing, the others only by
        // number and name.
        backend.albums['123456'] = api.AlbumResponse(
          entries: [
            api.AlbumEntryResponse(
              season: 0,
              number: 1,
              id: 'entry-0-1',
              kind: 'starter',
              day: 0,
              week: 0,
              subjectPosition: b.subjectPosition,
              artistPosition: b.artistPosition,
              title: b.title,
              copies: 2,
              character: b,
              rarity: 'adventurer',
              own: true,
            ),
            api.AlbumEntryResponse(
              season: 1,
              number: 2,
              id: 'entry-1-2',
              kind: 'hero',
              day: 9,
              week: 7,
              subjectPosition: b.subjectPosition,
              artistPosition: b.artistPosition,
              title: b.title,
              theme: 'beach',
              copies: 1,
              character: b,
              rarity: 'legend',
              promptAuthorPosition: a.subjectPosition,
              defaultPrompt: true,
              crown: 'arena',
              crownPlace: 1,
              arena: api.ArenaStanding(
                place: 1,
                rating: 3.27,
                score: 6.5,
                matchups: 8,
                opponents: 0.58,
              ),
              arenaMine: api.ArenaStanding(
                place: 2,
                rating: 2,
                score: 1,
                matchups: 2,
                qualified: true,
              ),
              arenaTotal: 14,
              arenaMineTotal: 12,
            ),
            api.AlbumEntryResponse(
              season: 1,
              number: 3,
              id: 'entry-1-3',
              kind: 'card',
              day: 9,
              week: 7,
              subjectPosition: a.subjectPosition,
              artistPosition: a.artistPosition,
              title: a.title,
              theme: 'beach',
              copies: 1,
              character: a,
              role: 'enemy',
              stars: 11,
              rarity: 'enemy',
              boostStars: 6,
              arenaStars: 2,
            ),
            api.AlbumEntryResponse(
              season: 1,
              number: 1,
              id: 'entry-1-1',
              kind: 'card',
              day: 9,
              week: 7,
              subjectPosition: a.subjectPosition,
              artistPosition: a.artistPosition,
              title: a.title,
              theme: 'beach',
              copies: 0,
              holders: 2,
              role: 'boss',
              stars: 11,
              rarity: 'boss',
            ),
          ],
        );
        final [starter, hero, owned, blank] = await admin.cardAlbum();
        expect(backend.requests.last.url.path, '/servers/123456/trading-post/album');
        expect(
          (starter.label, starter.kind, starter.card?.id, starter.copies, starter.rarity),
          ('#0-1', AlbumKind.starter, b.id, 2, Rarity.adventurer),
        );
        expect(
          (
            blank.label,
            blank.kind,
            blank.card,
            blank.owned,
            blank.role,
            blank.cardRarity,
            blank.theme,
          ),
          ('#1-1', AlbumKind.card, null, false, CardRole.boss, CardRarity.boss, DailyTheme.beach),
        );
        expect((blank.holders, owned.holders), (2, null));
        final [missing] = await admin.missingCards(called);
        expect(
          backend.requests.last.url.path,
          '/servers/123456/trading-post/calls/${called.id}/missing',
        );
        expect((missing.id, missing.holders), (blank.id, 2));
        backend.tradeNeeds['123456'] = api.TradeNeedsResponse(holders: 2, needs: {a.id: 1});
        final needs = await admin.tradeNeeds(blank);
        expect(backend.requests.last.url.path, '/servers/123456/trading-post/needs/${blank.id}');
        expect(needs.holders, 2);
        expect(needs.missing, {a.id: 1});
        expect(blank.subject, admin.server.players[a.subjectPosition].name);
        expect(blank.artist, admin.server.players[a.artistPosition].name, reason: 'even a blank');
        expect(starter.own, isTrue);
        final name = admin.server.players[a.subjectPosition].name;
        expect(
          (hero.crown, hero.crownPlace, hero.promptAuthor, hero.defaultPrompt, hero.rarity),
          (AlbumCrown.arena, 1, name, true, Rarity.legend),
        );
        expect(
          (hero.arena?.place, hero.arena?.ratingText, hero.arena?.opponentsPercent),
          (1, '3.27', 58),
        );
        expect((hero.arenaMine?.place, hero.arenaMine?.matchups), (2, 2));
        expect((hero.arenaTotal, hero.arenaMineTotal), (14, 12));
        expect(
          owned.starParts,
          const ChallengerStars(boost: 6, arena: 2),
          reason: '3 drawn, 6 boost, 2 Arena',
        );
        expect(owned.sleeved, isFalse);

        final albumOf = backend.albums['123456']!;
        backend.albums['123456'] = api.AlbumResponse(
          entries: [
            for (final e in albumOf.entries)
              e.kind == 'card' ? (api.AlbumEntryResponse.fromJson(e.toJson())!..sleeved = true) : e,
          ],
          sleevedDays: [9],
        );
        final stars = admin.stars;
        final sleeved = await admin.sleeveDay(9);
        final sleeve = backend.requests.last;
        expect(
          (sleeve.method, sleeve.url.path),
          ('POST', '/servers/123456/trading-post/sleeves/9'),
        );
        expect((sleeved.day, sleeved.stars, sleeved.withdrawn), (9, 3, 0));
        expect(admin.stars, stars + 3, reason: 'the stars it brought');
        expect(
          [for (final e in sleeved.album) e.sleeved],
          [false, false, true, true],
          reason: 'its cards, not the starter or the hero',
        );
      },
    );

    test('the campaign: sharing a hero and borrowing one for a stage', () async {
      admin = await signedUpAgain('alex');
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      final [a, b, ...] = [for (final d in backend.drawings.values) d.character];
      final ids = [a.id, b.id];
      api.CampaignSharedHero shared(
        int owner,
        api.CharacterResponse character, {
        bool owned = false,
      }) => api.CampaignSharedHero(
        ownerPosition: owner,
        character: character,
        upgrades: ['outline'],
        element: 'fire',
        owned: owned,
      );
      api.CampaignWorldResponse world({api.CampaignSharedHero? support}) =>
          api.CampaignWorldResponse(
            week: 7,
            name: 'The Duchy of Lost Socks',
            presenter: null,
            challengers: [
              api.CampaignChallenger(
                ranked: api.RankedChallenger(
                  character: b,
                  stars: 3,
                  fights: 1,
                  wins: 0,
                  place: 1,
                  heroRarity: null,
                  promptAuthorPosition: null,
                ),
                rating: null,
                arenaStars: 0,
              ),
            ],
            stages: [
              api.CampaignStageResponse(
                number: 1,
                theme: 'volcano',
                name: 'Mount Burnt Toast',
                fights: [
                  [ids[1]],
                ],
                ability: 'crowd',
                twist: 'rainbow',
                heroPar: 2,
                cleared: false,
                support: support,
              ),
            ],
          );
      backend.campaign['123456'] = api.CampaignResponse(
        worlds: [world()],
        sharedHero: null,
        sharedHeroes: [shared(2, a), shared(3, b, owned: true)],
      );
      final [parsed] = await admin.campaignWorlds();
      final sharing = admin.campaignSharing;
      expect(sharing.yours, isNull);
      expect(
        [for (final s in sharing.others) (s.owner.name, s.hero.card.id, s.owned)],
        [('Robin', ids[0], false), ('Kim', ids[1], true)],
      );
      final robins = sharing.others.first.hero;
      expect(robins.shown, [UpgradeEffect.outline]);
      expect(robins.element, ElementKind.fire);

      final mine = admin.collection.first;
      backend.campaignShares['123456'] = api.CampaignResponse(
        worlds: [world()],
        sharedHero: shared(0, a),
      );
      final after = await admin.shareCampaignHero(mine);
      expect(backend.requests.last.method, 'PUT');
      expect(backend.requests.last.url.path, '/servers/123456/campaign/shared-hero');
      expect(jsonDecode(backend.requests.last.body), {'character_id': mine.card.id});
      expect(after.yours!.owner.name, 'Alex');
      expect(admin.campaignSharing.others, isEmpty);

      backend.campaignSupports['123456'] = world(support: shared(2, a));
      final stage = parsed.stages.single;
      final borrowed = await admin.campaignSupport(parsed, stage, sharing.others.first);
      expect(backend.requests.last.url.path, '/servers/123456/campaign/7/stages/1/support');
      expect(jsonDecode(backend.requests.last.body), {'owner_position': 2});
      final support = borrowed.progressOf(borrowed.stages.single).support!;
      expect((support.owner.name, support.hero.card.id), ('Robin', ids[0]));
    });

    test("players who don't manage servers have the campaign too", () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      expect(admin.canManageServers, isFalse);
      expect(admin.hasCampaign, isTrue);
    });

    test('the pool and collection say who wrote a challenger\'s prompt', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      final [written, premade, ...] = [for (final d in backend.drawings.values) d.character];
      written.promptAuthorPosition = 2;
      premade.defaultPrompt = true;
      await admin.launch();
      final cards = {for (final card in admin.pool) card.id: card};
      expect((cards[written.id]!.promptAuthor, cards[written.id]!.premadePrompt), ('Robin', false));
      expect((cards[premade.id]!.promptAuthor, cards[premade.id]!.premadePrompt), (null, true));
      final owned = admin.collection.firstWhere((o) => o.card.id == written.id);
      expect(owned.card.promptAuthor, 'Robin');
    });

    test('the finale: the weekly heroes and the week ranking', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      expect(admin.weeklyHeroes, isEmpty);
      expect(await admin.weekRanking(), isNull, reason: 'not before the first week is over');
      expect(admin.rateUp, isEmpty);

      final [left, right, ...] = [for (final d in backend.drawings.values) d.character];
      // Crowned as the 1st place.
      backend.weeklyHeroes['123456'] = [
        api.WeeklyHeroResponse(character: right, day: 7, stars: 9, place: 1),
      ];
      backend.rankings['123456'] = api.RankingResponse(
        day: 7,
        challengers: [
          api.RankedChallenger(
            character: right,
            stars: 9,
            fights: 1,
            wins: 1,
            place: 1,
            heroRarity: 'legend',
            artistBoostStars: 8,
            promptAuthorPosition: 2,
            defaultPrompt: true,
            boosts: [
              api.RankedBoost(boosterPosition: 1, stars: 3, byChance: false),
              api.RankedBoost(boosterPosition: 3, stars: 3, byChance: true),
            ],
            foughtBy: [api.RankedFight(playerPosition: 4, challengerWon: true)],
          ),
          api.RankedChallenger(
            character: left,
            stars: 6,
            fights: 0,
            wins: 0,
            place: 2,
            heroRarity: 'hero',
            promptAuthorPosition: null,
          ),
        ],
      );
      await admin.refreshDay();
      final hero = admin.weeklyHeroes.single;
      expect((hero.card.id, hero.day, hero.stars, hero.place), (right.id, 7, 9, 1));
      final ranking = (await admin.weekRanking())!;
      expect(backend.requests.last.url.path, '/servers/123456/ranking');
      expect(ranking.day, 7);
      expect(
        [for (final r in ranking.challengers) (r.place, r.heroRarity, r.artistBoostStars)],
        [(1, Rarity.legend, 8), (2, Rarity.hero, 0)],
      );
      expect([for (final r in ranking.heroes) r.card.id], [right.id, left.id]);
      expect(
        [for (final r in ranking.challengers) (r.card.id, r.stars, r.fights, r.wins)],
        [(right.id, 9, 1, 1), (left.id, 6, 0, 0)],
      );
      // Who wrote, boosted and fought it, for its details.
      final top = ranking.challengers.first;
      expect((top.promptAuthor!.name, top.defaultPrompt), ('Robin', true));
      expect(
        [for (final b in top.boosts) (b.booster.name, b.stars, b.byChance)],
        [('Sam', 3, false), ('Kim', 3, true)],
      );
      expect([for (final f in top.foughtBy) (f.player.name, f.challengerWon)], [('Jo', true)]);
      expect(top.boostStars, 6);
      final bottom = ranking.challengers.last;
      expect(bottom.promptAuthor, isNull);
      expect(bottom.boosts, isEmpty);
      expect(bottom.foughtBy, isEmpty);
      // The hero is rate-up now, alone.
      expect(admin.rateUp, {right.id});
    });

    test(
      'the standard banner: a starter legend you choose is rated up until you pull it',
      () async {
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        await admin.startSetup();
        await drawAll(admin);
        // Played alone, you drew the legend: it is Sam's drawing
        // here, so you don't own it yet.
        final legends = [
          for (final d in backend.drawings.values)
            if (d.character.rarity == 'legend') d.character,
        ];
        expect(legends, isNotEmpty);
        legends.first.artistPosition = 1;
        await admin.launch();
        expect(
          [for (final c in admin.starterLegends) c.id],
          [legends.first.id],
          reason: 'only the ones you lack',
        );
        expect(admin.standardRateUp, isNull);
        expect(admin.canChooseStandardRateUp, isTrue);
        expect(admin.rateUpOf(GachaBanner.standard), isEmpty);
        final [legend, ...] = admin.starterLegends;
        expect(legend.rarity, Rarity.legend);

        await admin.chooseStandardRateUp(legend);
        expect(backend.standardRateUps.values, [legend.id]);
        expect(admin.standardRateUp, legend.id);
        expect(admin.canChooseStandardRateUp, isFalse);
        expect(admin.rateUpOf(GachaBanner.standard), {legend.id});
        // Pulls on it go on as before.
        expect(admin.bannerOpen(GachaBanner.standard), isTrue);
        await expectLater(admin.chooseStandardRateUp(legend), throwsA(isA<ApiException>()));

        // Pulled: used up, with no second choice.
        // The fake pulls round-robin through the pool, so it comes up.
        var pulled = <PullOutcome>[];
        while (!pulled.any((o) => o.card.id == legend.id)) {
          expect(admin.standardRateUp, legend.id, reason: 'until it is pulled');
          pulled = await admin.pull(1);
        }
        expect(admin.standardRateUp, isNull);
        expect(admin.standardRateUpPulled, legend.id);
        expect(admin.rateUpOf(GachaBanner.standard), isEmpty);
        expect(admin.canChooseStandardRateUp, isFalse);
      },
    );

    test(
      "the Arena: today's matchups, votes and the pack's stars, its winners and ranking",
      () async {
        await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        await admin.startSetup();
        await drawAll(admin);
        await admin.launch();
        expect(admin.arena, isNull, reason: 'not in the first week');
        expect((await admin.arenaRound()).status, isNull);
        expect(admin.arenaRateUp, isEmpty);
        expect(admin.bannerOpen(GachaBanner.arena), isFalse);

        final [left, right, other, ...] = [for (final d in backend.drawings.values) d.character];
        backend.arenaStatus['123456'] = api.ArenaStatus(
          week: 7,
          endsOn: 14,
          challengers: 9,
          votesToday: 0,
          cap: 2,
          pack: 2,
          packStars: 3,
          rewarded: false,
        );
        backend.arenaMatchups['123456'] = [
          [left, right],
          [right, other],
        ];
        await admin.refreshDay();
        expect((admin.arena!.week, admin.arena!.endsOn, admin.arena!.packLeft), (7, 14, 2));
        final round = await admin.arenaRound();
        expect(backend.requests.last.url.path, '/servers/123456/arena');
        final (first, second) = round.matchup!;
        expect((first.id, second.id), (left.id, right.id));

        final stars = admin.stars;
        var next = await admin.arenaVote(first, second, winner: second);
        expect(backend.requests.last.url.path, '/servers/123456/arena/votes');
        expect(backend.arenaVotes.last, {
          'challenger_ids': [left.id, right.id],
          'winner_id': right.id,
        });
        expect((next.status!.votesToday, next.status!.rewarded), (1, false));
        expect(admin.stars, stars);
        // A draw ("can't decide") finishes the pack: its stars are yours.
        next = await admin.arenaVote(next.matchup!.$1, next.matchup!.$2);
        expect(backend.arenaVotes.last['winner_id'], isNull);
        expect(next.matchup, isNull, reason: "that's all for today");
        expect((next.status!.rewarded, next.status!.canVote), (true, false));
        expect(admin.stars, stars + 3);
        expect(admin.arena!.packLeft, 0, reason: 'the hub knows too');

        backend.arenaWinners['123456'] = [
          api.ArenaHeroResponse(character: other, week: 7, place: 1),
        ];
        backend.arenaRankings['123456'] = api.ArenaRankingResponse(
          week: 7,
          endsOn: 14,
          minMatchups: 5,
          challengers: [
            api.ArenaRanked(
              character: other,
              place: 1,
              heroRarity: 'legend',
              rating: 2.5,
              score: 3.5,
              matchups: 4,
              opponents: 0.584,
              promptAuthorPosition: 1,
              defaultPrompt: true,
            ),
            api.ArenaRanked(
              character: left,
              place: 2,
              heroRarity: null,
              rating: 0.5,
              score: 0,
              matchups: 2,
              qualified: false,
            ),
          ],
        );
        await admin.refreshDay();
        final winner = admin.arenaWinners.single;
        expect((winner.card.id, winner.week, winner.place), (other.id, 7, 1));
        final ranking = (await admin.arenaRanking())!;
        expect(backend.requests.last.url.path, '/servers/123456/arena/ranking');
        expect((ranking.week, ranking.endsOn), (7, 14));
        expect(
          [for (final r in ranking.winners) (r.card.id, r.winnerRarity, r.record)],
          [(other.id, Rarity.legend, '3½ of 4')],
        );
        expect(ranking.challengers.last.record, '0 of 2');
        expect([for (final r in ranking.challengers) r.ratingText], ['2.50', '0.50']);
        // How often each would beat an average drawing: 2.5 / 3.5 and 0.5 / 1.5.
        expect([for (final r in ranking.challengers) r.beatsAverageText], ['71.4%', '33.3%']);
        expect([for (final r in ranking.challengers) r.qualified], [true, false]);
        expect(
          [for (final r in ranking.challengers) r.opponentsPercent],
          [58, null],
          reason: 'null when not sent',
        );
        expect(ranking.minMatchups, Arena.minMatchups, reason: 'as the API sends it');
        // Who wrote its prompt, by roster position; none when not sent.
        expect(
          [for (final r in ranking.challengers) r.promptAuthor?.name],
          [admin.server.players[1].name, null],
        );
        expect([for (final r in ranking.challengers) r.defaultPrompt], [true, false]);
        expect(ranking.mine, isFalse);
        expect([for (final r in ranking.challengers) r.mine], [null, null], reason: 'none sent');

        // Your own ranking, from your votes, with everyone's standings.
        backend.myArenaRankings['123456'] = api.ArenaRankingResponse(
          mine: true,
          week: 7,
          endsOn: 14,
          minMatchups: 1,
          challengers: [
            api.ArenaRanked(
              character: left,
              place: 1,
              rating: 3,
              score: 1.5,
              matchups: 2,
              everyone: api.ArenaStanding(
                place: 2,
                rating: 0.5,
                score: 0,
                matchups: 2,
                qualified: false,
              ),
            ),
            api.ArenaRanked(
              character: other,
              place: 2,
              heroRarity: 'legend',
              rating: 1,
              score: 0,
              matchups: 0,
              qualified: false,
              everyone: api.ArenaStanding(
                place: 1,
                rating: 2.5,
                score: 3.5,
                matchups: 4,
                opponents: 0.584,
              ),
            ),
          ],
        );
        final mine = (await admin.arenaRanking(mine: true))!;
        expect(
          backend.requests.last.url.toString(),
          endsWith('/servers/123456/arena/ranking?mine=true'),
        );
        expect((mine.mine, mine.minMatchups, mine.voted), (true, 1, true));
        expect(
          [for (final r in mine.challengers) (r.place, r.record, r.qualified)],
          [(1, '1½ of 2', true), (2, '0 of 0', false)],
        );
        expect(
          [for (final r in mine.challengers) (r.everyone!.place, r.everyone!.qualified)],
          [(2, false), (1, true)],
        );
        expect(mine.challengers.last.everyone!.opponentsPercent, 58);
        expect(mine.challengers.last.winnerRarity, Rarity.legend);

        // This week's, so far: always asked anew, as your votes change it.
        backend.myOpenArenaRankings['123456'] = api.ArenaRankingResponse(
          mine: true,
          week: 14,
          endsOn: 21,
          minMatchups: 1,
          challengers: [
            api.ArenaRanked(
              character: left,
              place: 1,
              rating: 1,
              score: 0,
              matchups: 0,
              qualified: false,
            ),
          ],
        );
        final open = (await admin.arenaRanking(mine: true, thisWeek: true))!;
        expect(
          backend.requests.last.url.toString(),
          endsWith('/servers/123456/arena/ranking?mine=true&this_week=true'),
        );
        expect((open.week, open.voted, open.challengers.single.everyone), (14, false, null));
        final asked = backend.requests.length;
        await admin.arenaRanking(mine: true, thisWeek: true);
        expect(backend.requests.length, asked + 1, reason: 'never kept');
      },
    );

    test('the week ranking is kept on the device until the next week is over', () async {
      final cache = FakeLocalCache();
      final alex = ApiGameSession(
        api: ApiClient(
          baseUrl: 'https://api.example',
          auth: FakeAuthClient(token: 'alex', profile: const AuthProfile()),
          httpClient: backend.client,
        ),
        retryDelay: Duration.zero,
        sketchStore: store,
        localCache: cache,
      );
      await alex.start();
      await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await alex.startSetup();
      await drawAll(alex);
      await alex.launch();
      int rankingRequests() =>
          backend.requests.where((r) => r.url.path.endsWith('/ranking')).length;

      expect(await alex.weekRanking(), isNull);
      expect(cache.entries.keys, [
        'last-server',
      ], reason: 'nothing to keep before the first week is over');

      final [card, ...] = [for (final d in backend.drawings.values) d.character];
      api.RankingResponse ranking(int day, int stars, int artistBoostStars) => api.RankingResponse(
        day: day,
        challengers: [
          api.RankedChallenger(
            character: card,
            stars: stars,
            fights: 1,
            wins: 1,
            place: 1,
            heroRarity: null,
            promptAuthorPosition: null,
            artistBoostStars: artistBoostStars,
          ),
        ],
      );
      backend.rankings['123456'] = ranking(7, 6, 3);
      backend.days['123456'] = 8;
      await alex.refreshDay();
      final before = rankingRequests();
      expect((await alex.weekRanking())!.day, 7);
      expect(rankingRequests(), before + 1);
      expect((await alex.weekRanking())!.challengers.single.stars, 6, reason: 'from the device');
      expect(rankingRequests(), before + 1, reason: 'kept until the next week is over');

      // One kept before rankings had the artists' boost stars is asked again.
      final kept = jsonDecode(cache.read('ranking:123456')!) as Map<String, dynamic>;
      for (final entry in (kept['json'] as Map)['challengers'] as List) {
        (entry as Map).remove('artist_boost_stars');
      }
      cache.write('ranking:123456', jsonEncode(kept));
      await alex.weekRanking();
      expect(rankingRequests(), before + 2, reason: 'no artist boost stars kept');
      expect(cache.read('ranking:123456'), contains('artist_boost_stars'));

      // Refreshed by hand.
      backend.rankings['123456'] = ranking(7, 7, 4);
      expect((await alex.weekRanking(refresh: true))!.challengers.single.stars, 7);
      expect(rankingRequests(), before + 3);

      // Day 15: the next week is over, so its ranking is asked for.
      backend.rankings['123456'] = ranking(14, 7, 4);
      backend.days['123456'] = 15;
      await alex.refreshDay();
      expect((await alex.weekRanking())!.day, 14);
      expect(rankingRequests(), before + 4);

      await alex.signOut();
      expect(cache.entries, isEmpty, reason: 'the next player on this device starts fresh');
    });

    test(
      'player stats: every player ranked with their trophies, kept for the day or the week',
      () async {
        final cache = FakeLocalCache();
        final alex = ApiGameSession(
          api: ApiClient(
            baseUrl: 'https://api.example',
            auth: FakeAuthClient(token: 'alex', profile: const AuthProfile()),
            httpClient: backend.client,
          ),
          retryDelay: Duration.zero,
          sketchStore: store,
          localCache: cache,
        );
        await alex.start();
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        await alex.startSetup();
        await drawAll(alex);
        await alex.launch();
        int statsRequests() =>
            backend.requests.where((r) => r.url.path.endsWith('/player-stats')).length;
        api.PlayerStatsResponse answer(
          String period,
          int from,
          int to,
          int alexWins, {
          bool secret = false,
        }) => api.PlayerStatsResponse(
          period: period,
          fromDay: from,
          toDay: to,
          trophyStars: 3,
          stats: [
            api.PlayerStat(
              key: 'most-wins',
              secret: false,
              players: [
                api.PlacedPlayer(playerPosition: 0, value: alexWins, place: 1, trophies: 2),
                api.PlacedPlayer(playerPosition: 1, value: alexWins, place: 1, trophies: 0),
                api.PlacedPlayer(playerPosition: 2, value: 1, place: 3, trophies: 1),
              ],
            ),
            api.PlayerStat(
              key: 'most-boosted',
              secret: secret,
              players: [
                api.PlacedPlayer(
                  playerPosition: 0,
                  value: secret ? null : 4,
                  place: secret ? null : 1,
                  trophies: 0,
                ),
              ],
            ),
            api.PlayerStat(key: 'a-stat-from-the-future', secret: false),
          ],
          portrayed: [
            api.PortrayedPlayer(playerPosition: 0, challengers: 0),
            api.PortrayedPlayer(playerPosition: 1, challengers: 2),
          ],
          boostBalance: period == 'week'
              ? api.BoostBalanceResponse(
                  fromDay: -6,
                  toDay: -1,
                  fights: 10,
                  heroWins: 9,
                  minFights: 6,
                  previousStars: 3,
                  step: 2,
                  stars: 5,
                )
              : null,
          boostNextWeek: period == 'week',
        );

        expect(
          await alex.playerStats(StatPeriod.lastWeek),
          isNull,
          reason: 'before the first week is over',
        );
        expect(cache.entries.keys, ['last-server']);
        backend.playerStats[('123456', 'week')] = answer('week', 1, 1, 2, secret: true);
        final week = (await alex.playerStats(StatPeriod.week))!;
        expect(backend.requests.last.url.queryParameters['period'], 'week');
        expect(
          (week.period, week.fromDay, week.toDay, week.trophyStars),
          (StatPeriod.week, 1, 1, 3),
        );
        expect(week.stats.map((s) => s.kind), [
          PlayerStatKind.mostWins,
          PlayerStatKind.mostBoosted,
        ], reason: "a stat it doesn't know is left out");
        final [wins, boosted] = week.stats;
        expect(
          [for (final p in wins.players) (p.player.name, p.value, p.place, p.trophies)],
          [('Alex', 2, 1, 2), ('Sam', 2, 1, 0), ('Robin', 1, 3, 1)],
        );
        expect(wins.players.first.player.isYou, isTrue);
        expect(
          (boosted.secret, boosted.players.single.value, boosted.players.single.place),
          (true, null, null),
        );
        expect(
          [for (final (player, n) in week.portrayed) (player.name, n)],
          [('Alex', 0), ('Sam', 2)],
        );
        final balance = week.boostBalance!;
        expect((balance.heroWins, balance.challengerWins, balance.heroPercent), (9, 1, 90));
        expect(
          (balance.previousStars, balance.change, balance.stars, balance.minFights),
          (3, 2, 5, 6),
        );
        expect(week.boostNextWeek, isTrue);
        final before = statsRequests();
        backend.playerStats[('123456', 'week')] = answer('week', 1, 1, 3, secret: true);
        expect(
          (await alex.playerStats(StatPeriod.week))!.stats.first.players.first.value,
          2,
          reason: 'kept for the day',
        );
        expect(statsRequests(), before);
        expect(
          (await alex.playerStats(StatPeriod.week, refresh: true))!.stats.first.players.first.value,
          3,
        );
        expect(statsRequests(), before + 1);
        backend.days['123456'] = 2;
        await alex.refreshDay();
        await alex.playerStats(StatPeriod.week);
        expect(statsRequests(), before + 2, reason: 'asked again the next day');
        await alex.playerStats(StatPeriod.week);
        await alex.submitChallenger(doodle);
        await alex.playerStats(StatPeriod.week);
        expect(statsRequests(), before + 3, reason: "today's hurries count once you drew");

        backend.playerStats[('123456', 'last-week')] = answer('last-week', 1, 7, 3);
        backend.days['123456'] = 8;
        await alex.refreshDay();
        expect((await alex.playerStats(StatPeriod.lastWeek))!.stats[1].players.single.value, 4);
        expect(statsRequests(), before + 4);
        backend.playerStats[('123456', 'last-week')] = answer('last-week', 1, 7, 5);
        expect(
          (await alex.playerStats(StatPeriod.lastWeek))!.stats.first.players.first.value,
          3,
          reason: 'kept',
        );
        expect(statsRequests(), before + 4);
        expect(
          (await alex.playerStats(
            StatPeriod.lastWeek,
            refresh: true,
          ))!.stats.first.players.first.value,
          5,
        );
        backend.days['123456'] = 15;
        await alex.refreshDay();
        await alex.playerStats(StatPeriod.lastWeek);
        expect(statsRequests(), before + 6, reason: 'the next week is over');

        // Revealed, for server admins: asked anew with reveal=true every time,
        // never kept.
        final asked = statsRequests();
        await alex.playerStats(StatPeriod.week, reveal: true);
        await alex.playerStats(StatPeriod.week, reveal: true);
        expect(backend.requests.last.url.queryParameters, {'period': 'week', 'reveal': 'true'});
        expect(statsRequests(), asked + 2);
        await alex.playerStats(StatPeriod.week);
        expect(backend.requests.last.url.queryParameters, {
          'period': 'week',
        }, reason: 'not the revealed one');
      },
    );

    test("this week's win rates, from last week's Arena", () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      expect((await admin.winRates())!.rates, isEmpty, reason: 'none in the first week');

      api.WinRatesResponse rates_(int from, List<api.WinRate> rates) => api.WinRatesResponse(
        fromDay: from,
        toDay: from + 6,
        matchupsPerVoter: 3,
        minVoters: 3,
        confidence: 95,
        extraStars: 1,
        winRates: rates,
      );
      backend.winRates['123456'] = rates_(8, [
        api.WinRate(
          playerPosition: 1,
          againstPosition: 2,
          matchups: 12,
          wins: 9,
          voters: 4,
          winsNeeded: 9,
          extraStars: 1,
        ),
        api.WinRate(
          playerPosition: 2,
          againstPosition: 1,
          matchups: 12,
          wins: 3,
          voters: 4,
          winsNeeded: 9,
          extraStars: 0,
        ),
      ]);
      final rates = (await admin.winRates())!;
      expect(backend.requests.last.url.path, '/servers/123456/win-rates');
      expect((rates.fromDay, rates.toDay), (8, 14));
      expect(
        [
          for (final r in rates.rates)
            (
              r.player.name,
              r.against.name,
              r.matchups,
              r.wins,
              r.voters,
              r.winsNeeded,
              r.extraStars,
            ),
        ],
        [('Sam', 'Robin', 12, 9, 4, 9, 1), ('Robin', 'Sam', 12, 3, 4, 9, 0)],
      );
      expect((rates.extraStars('Sam', 'Robin'), rates.extraStars('Robin', 'Sam')), (1, 0));

      // 6 of 6 is enough wins, but not from 2 voters.
      backend.winRates['123456'] = rates_(8, [
        api.WinRate(
          playerPosition: 1,
          againstPosition: 2,
          matchups: 6,
          wins: 6,
          voters: 2,
          winsNeeded: 6,
          extraStars: 0,
        ),
      ]);
      final few = (await admin.winRates(refresh: true))!.rates.single;
      expect((few.winsNeeded, few.extraStars), (6, 0));
    });

    test(
      'win rates are kept for the week, fight days for the day and past fights for good',
      () async {
        final cache = FakeLocalCache();
        final alex = ApiGameSession(
          api: ApiClient(
            baseUrl: 'https://api.example',
            auth: FakeAuthClient(token: 'alex', profile: const AuthProfile()),
            httpClient: backend.client,
          ),
          retryDelay: Duration.zero,
          localCache: cache,
        );
        await alex.start();
        await alex.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
        await alex.startSetup();
        await drawAll(alex);
        await alex.launch();
        int requests(String path) =>
            backend.requests.where((r) => r.url.path == '/servers/123456$path').length;

        // Win rates: kept until their week is over.
        expect((await alex.winRates())!.rates, isEmpty);
        expect((await alex.winRates())!.rates, isEmpty);
        expect(requests('/win-rates'), 1, reason: 'from the device');
        expect(
          cache.entries.keys,
          contains('win-rates:v5:123456'),
          reason: 'not the ones kept from the fights',
        );
        backend.days['123456'] = 7;
        await alex.refreshDay();
        expect(
          (await alex.winRates())!.rates,
          isEmpty,
          reason: 'the week of days 1 to 7 is not over',
        );
        expect(requests('/win-rates'), 1);
        expect((await alex.winRates(refresh: true))!.rates, isEmpty, reason: 'refreshed by hand');
        expect(requests('/win-rates'), 2);
        backend.winRates['123456'] = api.WinRatesResponse(
          fromDay: 1,
          toDay: 7,
          matchupsPerVoter: 3,
          minVoters: 3,
          confidence: 95,
          extraStars: 1,
          winRates: [
            api.WinRate(
              playerPosition: 1,
              againstPosition: 2,
              matchups: 12,
              wins: 12,
              voters: 4,
              winsNeeded: 9,
              extraStars: 1,
            ),
          ],
        );
        backend.days['123456'] = 8;
        await alex.refreshDay();
        expect((await alex.winRates())!.rates, hasLength(1));
        expect(requests('/win-rates'), 3, reason: 'a new week');
        backend.days['123456'] = 14;
        await alex.refreshDay();
        expect((await alex.winRates())!.fromDay, 1);
        expect(requests('/win-rates'), 3, reason: 'kept for the week of days 8 to 14');

        // Fight days: kept for the day.
        await alex.fightDays();
        await alex.fightDays();
        expect(requests('/fights'), 1);
        await alex.fightDays(refresh: true);
        expect(requests('/fights'), 2);
        backend.days['123456'] = 9;
        await alex.refreshDay();
        await alex.fightDays();
        expect(requests('/fights'), 3, reason: 'a new day');

        // A past day's fights are over: kept for good.
        await alex.fightsOn(4);
        await alex.fightsOn(4);
        expect(requests('/fights/4'), 1);
        expect(cache.entries.keys, contains('fights:v2:123456:4'));

        // A copy kept in a shape this version no longer reads, here one of
        // before victory stars (#540), is asked again instead of failing.
        cache.entries['fights:v2:123456:3'] = jsonEncode({
          'asked_on': 4,
          'json': [
            {
              'id': 'f1',
              'day': 3,
              'owner_position': 0,
              'challenger': {
                'id': 'c1',
                'title': 'Old challenger',
                'rarity': 'rare',
                'prompt': 'challenger',
                'artist_position': 1,
                'subject_position': 2,
              },
              'fighters': [],
              'by_chance': false,
              'outcome': {
                'fighter_stars': 0,
                'boost_stars': 0,
                'challenger_stars': 2,
                'fighter_extra_stars': 0,
                'challenger_extra_stars': 0,
                'fighters_win': false,
              },
            },
          ],
        });
        expect(await alex.fightsOn(3), isEmpty, reason: "the server's answer");
        expect(requests('/fights/3'), 1, reason: 'the old copy is asked again');
        await alex.fightsOn(3);
        expect(requests('/fights/3'), 1, reason: 'and kept again, readable');
        // One kept before the key's v2 is never read.
        cache.entries['fights:123456:5'] = cache.entries['fights:v2:123456:3']!;
        await alex.fightsOn(5);
        expect(requests('/fights/5'), 1);

        // Last week's breakdown of a player: kept until the next week is over.
        // One kept before 0.74.0, with their wins alone, is asked again.
        final sam = alex.server.players[1];
        cache.entries['player-week:1:123456'] = jsonEncode({
          'asked_on': alex.day,
          'json': {'from_day': 1, 'to_day': 7, 'player_position': 1, 'fights': [], 'hurries': []},
        });
        await alex.playerWeek(sam);
        await alex.playerWeek(sam);
        expect(requests('/player-stats/last-week/1'), 1, reason: 'not the one kept before 0.74.0');
        expect(cache.entries.keys, contains('player-week:v2:1:123456'));
        await alex.playerWeek(sam, refresh: true);
        expect(requests('/player-stats/last-week/1'), 2);
        backend.days['123456'] = 15;
        await alex.refreshDay();
        await alex.playerWeek(sam);
        expect(requests('/player-stats/last-week/1'), 3, reason: 'the next week is over');

        await alex.signOut();
        expect(cache.entries, isEmpty);
      },
    );

    test('seen tutorials are stored with the account', () async {
      expect(admin.tutorialsSeen, isEmpty);
      await admin.markTutorialSeen('draw');
      await admin.markTutorialSeen('draw');
      expect(admin.tutorialsSeen, {'draw'});
      final puts = backend.requests.where(
        (r) => r.method == 'PUT' && r.url.path.startsWith('/me/tutorials/'),
      );
      expect(puts.map((r) => r.url.path), ['/me/tutorials/draw'], reason: 'once');

      final again = await signedUpAgain('alex');
      expect(again.tutorialsSeen, {'draw'}, reason: 'on another device too');
    });

    test('failing to store a seen tutorial is not an error', () async {
      backend.rejectAll = (status: 500, detail: 'Down');
      await admin.markTutorialSeen('boost');
      expect(admin.tutorialsSeen, {'boost'});
    });

    test('a content entry from an older API names what is missing', () async {
      backend.contentEditors.add('kim');
      final editor = await signedUp('kim', 'Kim');
      // As the API returned them before hints had premade titles.
      backend.rawAnswers['/content/hints'] = [
        {
          'id': 'content-1',
          'theme': 'volcano',
          'text': 'a sauna regular',
          'created_at': '2026-10-12T10:00:00Z',
        },
      ];
      await expectLater(
        editor.contentEntries(HintPool.volcano),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'Unexpected content entry: "premade_title" is missing.',
          ),
        ),
      );
    });

    test('content editors manage the descriptions and premade titles', () async {
      // Players don't get the content screen.
      expect(admin.canEditContent, isFalse);

      backend.contentEditors.add('kim');
      final editor = await signedUp('kim', 'Kim');
      expect(editor.canEditContent, isTrue);
      final added = await editor.addContent(HintPool.volcano, const [
        HintDraft(text: 'a sauna regular', premadeTitle: 'Lord of the Top Bench'),
        HintDraft(text: 'a toast burner', premadeTitle: 'The Toast Incinerator'),
      ]);
      final post = backend.requests.last;
      expect((post.method, post.url.path), ('POST', '/content/hints'));
      expect(jsonDecode(post.body), {
        'theme': 'volcano',
        'hints': [
          {'text': 'a sauna regular', 'premade_title': 'Lord of the Top Bench'},
          {'text': 'a toast burner', 'premade_title': 'The Toast Incinerator'},
        ],
      });
      expect(added.added.map((e) => (e.text, e.premadeTitle)), [
        ('a sauna regular', 'Lord of the Top Bench'),
        ('a toast burner', 'The Toast Incinerator'),
      ]);
      expect(added.added.first.pool, HintPool.volcano);
      final again = await editor.addContent(HintPool.volcano, const [
        HintDraft(text: 'a toast burner', premadeTitle: 'Another'),
      ]);
      expect(again.added, isEmpty);
      expect(again.skipped, ['a toast burner']);

      final listed = await editor.contentEntries(HintPool.volcano);
      expect(
        backend.requests.last.url.toString(),
        'https://api.example/content/hints?theme=volcano',
      );
      expect(listed, hasLength(2));
      expect(await editor.contentEntries(HintPool.snow), isEmpty);

      await editor.retireContent(listed.first);
      final delete = backend.requests.last;
      expect((delete.method, delete.url.path), ('DELETE', '/content/hints/${listed.first.id}'));
      expect((await editor.contentEntries(HintPool.volcano)).map((e) => e.text), [
        'a toast burner',
      ]);
    });

    test('content editors add hints of several themes at once', () async {
      backend.contentEditors.add('kim');
      final editor = await signedUp('kim', 'Kim');
      await editor.addContent(HintPool.volcano, const [
        HintDraft(text: 'a sauna regular', premadeTitle: 'Lord of the Top Bench'),
      ]);
      final added = await editor.addContentBatch(const [
        ThemedHintDraft(
          pool: HintPool.volcano,
          text: 'a toast burner',
          premadeTitle: 'The Toast Incinerator',
        ),
        ThemedHintDraft(pool: HintPool.snow, text: 'a skier', premadeTitle: 'Slope Lord'),
        ThemedHintDraft(pool: HintPool.volcano, text: 'a sauna regular', premadeTitle: 'Another'),
      ]);
      final post = backend.requests.last;
      expect((post.method, post.url.path), ('POST', '/content/hints/batch'));
      expect(jsonDecode(post.body), {
        'hints': [
          {'theme': 'volcano', 'text': 'a toast burner', 'premade_title': 'The Toast Incinerator'},
          {'theme': 'snow', 'text': 'a skier', 'premade_title': 'Slope Lord'},
          {'theme': 'volcano', 'text': 'a sauna regular', 'premade_title': 'Another'},
        ],
      });
      expect(added.added.map((e) => (e.pool, e.text)), [
        (HintPool.volcano, 'a toast burner'),
        (HintPool.snow, 'a skier'),
      ]);
      expect(added.skipped, ['a sauna regular']);

      // A rejected batch shows the API's problems.
      await expectLater(
        editor.addContentBatch(const [
          ThemedHintDraft(pool: HintPool.snow, text: 'a skater', premadeTitle: 'A'),
          ThemedHintDraft(pool: HintPool.snow, text: 'A Skater', premadeTitle: 'B'),
        ]),
        throwsA(
          isA<ApiException>().having((e) => e.message, 'message', 'A row repeats another one'),
        ),
      );
      expect(await editor.contentEntries(HintPool.snow), hasLength(1));
    });

    test('content editors add starter prompts of several types at once', () async {
      backend.contentEditors.add('kim');
      final editor = await signedUp('kim', 'Kim');
      await editor.addSetupHints(SetupPrompt.mage, const ['their sidekick']);
      final added = await editor.addSetupHintsBatch(const [
        SetupHintDraft(prompt: SetupPrompt.alter, text: 'Them by night'),
        SetupHintDraft(prompt: SetupPrompt.mage, text: 'their sidekick'),
      ]);
      final post = backend.requests.last;
      expect((post.method, post.url.path), ('POST', '/content/setup-hints/batch'));
      expect(jsonDecode(post.body), {
        'hints': [
          {'prompt': 'alter', 'text': 'Them by night'},
          {'prompt': 'mage', 'text': 'their sidekick'},
        ],
      });
      expect(added.added.map((e) => (e.prompt, e.text)), [(SetupPrompt.alter, 'Them by night')]);
      expect(added.skipped, ['their sidekick']);
    });

    test('content editors manage the starter prompts', () async {
      backend.contentEditors.add('kim');
      final editor = await signedUp('kim', 'Kim');
      final added = await editor.addSetupHints(SetupPrompt.mage, const [
        'their hidden talent',
        'their sidekick',
      ]);
      final post = backend.requests.last;
      expect((post.method, post.url.path), ('POST', '/content/setup-hints'));
      expect(jsonDecode(post.body), {
        'prompt': 'mage',
        'texts': ['their hidden talent', 'their sidekick'],
      });
      expect(added.added.map((e) => (e.prompt, e.text)), [
        (SetupPrompt.mage, 'their hidden talent'),
        (SetupPrompt.mage, 'their sidekick'),
      ]);
      final again = await editor.addSetupHints(SetupPrompt.mage, const ['their sidekick']);
      expect(again.added, isEmpty);
      expect(again.skipped, ['their sidekick']);

      final listed = await editor.setupHints(SetupPrompt.mage);
      expect(
        backend.requests.last.url.toString(),
        'https://api.example/content/setup-hints?prompt=mage',
      );
      expect(listed, hasLength(2));
      expect(await editor.setupHints(SetupPrompt.rogue), isEmpty);

      await editor.retireSetupHint(listed.first);
      final delete = backend.requests.last;
      expect(
        (delete.method, delete.url.path),
        ('DELETE', '/content/setup-hints/${listed.first.id}'),
      );
      expect((await editor.setupHints(SetupPrompt.mage)).map((e) => e.text), ['their sidekick']);
    });

    test('a reload keeps the upgrades and the chosen element', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      backend.upgrades[('123456', 'player-uuid-1', admin.collection.first.card.id)] = (
        effects: ['shadow', 'light', 'element'],
        element: 'ice',
      );
      final again = await signedUpAgain('alex');
      final legend = again.collection.first;
      expect(legend.unlocked, [UpgradeEffect.shadow, UpgradeEffect.light, UpgradeEffect.element]);
      expect(legend.element, ElementKind.ice);
    });

    test('the element can be changed for free once unlocked', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      final id = admin.collection.first.card.id;
      backend.upgrades[('123456', 'player-uuid-1', id)] = (
        effects: ['shadow', 'outline', 'light', 'element'],
        element: 'fire',
      );
      final again = await signedUpAgain('alex');
      final owned = again.collection.first;
      expect(owned.element, ElementKind.fire);

      await again.changeElement(owned, ElementKind.storm);
      final put = backend.requests.last;
      expect(put.method, 'PUT');
      expect(put.url.path, '/servers/123456/collection/$id/element');
      expect(jsonDecode(put.body), {'element': 'storm'});
      expect(owned.element, ElementKind.storm);
      expect(owned.copies, 1, reason: 'nothing spent');
      expect((await signedUpAgain('alex')).collection.first.element, ElementKind.storm);

      final other = again.collection[1];
      await expectLater(
        again.changeElement(other, ElementKind.ice),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Unlock element first')),
      );
    });

    test('unlocked effects can be switched off, and stay so after a reload', () async {
      await admin.createServer(['Sam', 'Robin', 'Kim', 'Jo'], isTest: true);
      await admin.startSetup();
      await drawAll(admin);
      await admin.launch();
      final id = admin.collection.first.card.id;
      backend.upgrades[('123456', 'player-uuid-1', id)] = (
        effects: ['shadow', 'outline'],
        element: null,
      );
      final again = await signedUpAgain('alex');
      final owned = again.collection.first;
      expect(owned.shown, [UpgradeEffect.shadow, UpgradeEffect.outline]);

      await again.setEffectShown(owned, UpgradeEffect.outline, shown: false);
      final put = backend.requests.last;
      expect(put.method, 'PUT');
      expect(put.url.path, '/servers/123456/collection/$id/effects');
      expect(jsonDecode(put.body), {
        'hidden': ['outline'],
      });
      expect(owned.hidden, {UpgradeEffect.outline});
      expect(owned.shown, [UpgradeEffect.shadow]);
      expect(FighterEntry.fromOwned(owned).effects, [
        UpgradeEffect.shadow,
      ], reason: 'fighters leave it out too');

      await expectLater(
        again.setEffectShown(owned, UpgradeEffect.light, shown: false),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Unlock light first')),
      );
      expect((await signedUpAgain('alex')).collection.first.hidden, {UpgradeEffect.outline});
    });
  });

  test('profile first names fall back sensibly', () {
    expect(const AuthProfile(givenName: 'Pat', name: 'Patricia Doe').firstName, 'Pat');
    expect(const AuthProfile(name: 'Patricia Doe').firstName, 'Patricia');
    expect(const AuthProfile(nickname: 'pd').firstName, 'pd');
    expect(const AuthProfile().firstName, '');
  });

  group('errors never sign you out', () {
    test('a token the API rejects on startup shows on the sign-in screen', () async {
      final auth = FakeAuthClient(profile: const AuthProfile(givenName: 'Pat'));
      final backend = FakeBackend()..rejectAll = (status: 401, detail: 'Invalid access token');
      final session = sessionWith(auth, backend);

      await session.start();
      expect(session.phase, GamePhase.signIn);
      expect(session.signInProblem, contains('Invalid access token'));
      expect(auth.signOuts, 0, reason: 'only the player signs out');

      // Signing out from there starts over.
      await session.signOut();
      expect(auth.signOuts, 1);
      expect(session.signInProblem, isNull);
    });

    test('a token that cannot be fetched shows on the sign-in screen', () async {
      final auth = FakeAuthClient(
        profile: const AuthProfile(),
        tokenError: Exception('login_required'),
      );
      final session = sessionWith(auth, FakeBackend());
      await session.start();
      expect(session.phase, GamePhase.signIn);
      expect(session.signInProblem, contains('login_required'));
      expect(auth.signOuts, 0);
    });

    test('a missing permission is a normal error', () async {
      final auth = FakeAuthClient(profile: const AuthProfile(givenName: 'Pat'));
      final backend = FakeBackend()
        ..rejectAll = (status: 403, detail: 'Missing permission read:api');
      final session = sessionWith(auth, backend);
      await session.start();
      expect(session.phase, GamePhase.loadFailed);
      expect(session.loadProblem, contains('Missing permission read:api'));
      expect(session.signInProblem, isNull);
    });

    test('a server error on startup offers to try again, still signed in', () async {
      final auth = FakeAuthClient(profile: const AuthProfile(givenName: 'Sam'));
      final backend = FakeBackend()
        ..players['test-token'] = {'id': 'player-uuid-3', 'first_name': 'Sam'}
        ..rejectAll = (status: 500, detail: 'Down');
      final session = ApiGameSession(
        api: ApiClient(baseUrl: 'https://api.example/', auth: auth, httpClient: backend.client),
        retryDelay: Duration.zero,
      );

      await session.start();
      expect(session.phase, GamePhase.loadFailed);
      expect(session.loadProblem, contains('Down'));
      expect(auth.signOuts, 0);

      backend.rejectAll = null;
      await session.retryLoading();
      expect(session.phase, GamePhase.server);
      expect(session.loadProblem, isNull);
      expect(session.you.name, 'Sam');
    });

    test('a token rejected mid-game keeps you where you are, offering to sign out', () async {
      final auth = FakeAuthClient(profile: const AuthProfile());
      final backend = FakeBackend();
      final session = sessionWith(auth, backend);
      await session.start();
      await session.signUp('Pat');
      expect(session.phase, GamePhase.server);

      backend.rejectAll = (status: 401, detail: 'Invalid access token');
      final error = await session
          .createServer(['Sam', 'Robin', 'Kim', 'Jo'])
          .then<Object?>((_) => null, onError: (Object error) => error);
      expect(
        error,
        isA<SignInRejected>().having((e) => e.message, 'message', contains('Invalid access token')),
      );
      expect(session.phase, GamePhase.server);
      expect(session.you.name, 'Pat');
      expect(auth.signOuts, 0);

      // Fine again: nothing was lost.
      backend.rejectAll = null;
      await session.createServer(['Sam', 'Robin', 'Kim', 'Jo']);
      expect(session.phase, GamePhase.lobby);

      await (error! as SignInRejected).signOut();
      expect(auth.signOuts, 1);
      expect(session.phase, GamePhase.signIn);
    });

    test('other API errors keep you where you are', () async {
      final backend = FakeBackend();
      final session = sessionWith(FakeAuthClient(profile: const AuthProfile()), backend);
      await session.start();
      await session.signUp('Pat');
      await expectLater(session.previewServer('999999'), throwsA(isA<ApiException>()));
      expect(session.phase, GamePhase.server);
      expect(session.signInProblem, isNull);
    });
  });
}
