import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/api_client.dart';
import 'package:frontend/backend/api_game_session.dart';
import 'package:frontend/backend/auth_client.dart';
import 'package:frontend/game/game_app.dart';
import 'package:frontend/game/release_notes.dart';
import 'package:frontend/game/widgets/update_needed.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../backend/fakes.dart';

class _Launcher extends UrlLauncherPlatform {
  final List<(String, PreferredLaunchMode)> launched = [];
  bool broken = false;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (broken) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    launched.add((url, options.mode));
    return true;
  }
}

void main() {
  /// A session of an app of [version], and the version each request sent.
  (ApiGameSession, List<String?>) sessionOf(
    Future<String> Function()? version, {
    int status = 426,
  }) {
    final sent = <String?>[];
    final client = MockClient((request) async {
      sent.add(request.headers['X-App-Version']);
      return http.Response(jsonEncode({'detail': 'Too old.'}), status);
    });
    final session = ApiGameSession(
      api: ApiClient(
        baseUrl: 'https://api.example',
        auth: FakeAuthClient(profile: const AuthProfile(givenName: 'Pat')),
        appVersion: version,
        httpClient: client,
      ),
    );
    return (session, sent);
  }

  testWidgets('an app that is too old only leads to Google Play', (tester) async {
    final launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    final (session, sent) = sessionOf(() async => '0.122.0');
    await tester.pumpWidget(GameApp(session: session, splash: false));
    expect(find.text('Update the game'), findsNothing);

    await session.start();
    await tester.pumpAndSettle();
    expect(sent, ['0.122.0']);
    expect(session.updateNeeded, isTrue);
    expect(find.text('Update the game'), findsOneWidget);
    // The screen below can't be reached.
    expect(find.text('Try again').hitTestable(), findsNothing);

    await tester.tap(find.text('Open Google Play'));
    await tester.pump();
    expect(launcher.launched, [
      (UpdateNeeded.storePage.toString(), PreferredLaunchMode.externalApplication),
    ]);

    // Without anything to open the page, the screen stays as it is.
    launcher.broken = true;
    await tester.tap(find.text('Open Google Play'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Update the game'), findsOneWidget);
  });

  testWidgets('other problems don\'t ask to update', (tester) async {
    final (session, _) = sessionOf(() async => '0.122.0', status: 400);
    await tester.pumpWidget(GameApp(session: session, splash: false));
    await session.start();
    await tester.pumpAndSettle();
    expect(session.updateNeeded, isFalse);
    expect(find.text('Update the game'), findsNothing);
    expect(find.text('Try again').hitTestable(), findsOneWidget);
  });

  test('the web app, or one that can\'t tell its version, sends none', () async {
    for (final version in [null, () async => throw StateError('No release notes')]) {
      final (session, sent) = sessionOf(version, status: 400);
      await session.start();
      expect(sent, [null]);
    }
  });

  testWidgets('the installed version is the latest in the release notes', (tester) async {
    final version = await tester.runAsync(installedVersion);
    expect(version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    expect(version, (await tester.runAsync(loadReleaseNotes))!.first.version);
  });
}
