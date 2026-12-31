import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/backend/auth0_android_auth_client.dart';
import 'package:http/http.dart' as http;

/// Auth0's Android SDK, as the plugin calls it: what's asked of it, and what
/// it answers or throws.
class _FakeSdk {
  _FakeSdk() {
    for (final name in ['web_auth', 'credentials_manager']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        MethodChannel('auth0.com/auth0_flutter/$name'),
        (call) async {
          calls.add(call);
          final answer = answers[call.method];
          if (answer is PlatformException) throw answer;
          return answer;
        },
      );
    }
  }

  final calls = <MethodCall>[];
  final answers = <String, Object?>{};

  List<String> get methods => [for (final call in calls) call.method];

  Map<Object?, Object?> argumentsOf(String method) =>
      calls.firstWhere((call) => call.method == method).arguments as Map<Object?, Object?>;
}

final _credentials = {
  'accessToken': 'access',
  'idToken': 'id',
  'refreshToken': 'refresh',
  'expiresAt': '2026-12-28T21:00:00.000Z',
  'scopes': ['openid', 'offline_access'],
  'tokenType': 'Bearer',
  'userProfile': {'sub': 'auth0|1', 'given_name': 'Sam', 'name': 'Sam Doe'},
};

PlatformException _error(String code, {bool retryable = false}) =>
    PlatformException(code: code, message: code, details: {'_isRetryable': retryable});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeSdk sdk;
  final client = Auth0AndroidAuthClient(
    domain: 'auth.example',
    clientId: 'client',
    audience: 'https://api.example',
  );

  setUp(() => sdk = _FakeSdk());

  test('signs in through its own link, with a refresh token, and keeps the tokens', () async {
    sdk.answers['webAuth#login'] = _credentials;
    sdk.answers['credentialsManager#saveCredentials'] = true;
    expect(await client.signIn(), isTrue);
    final login = sdk.argumentsOf('webAuth#login');
    expect(login['scheme'], 'com.luvdav.drawing');
    // Android only opens the app for the scheme it's built with.
    expect(
      File('android/app/build.gradle.kts').readAsStringSync(),
      contains('manifestPlaceholders["auth0Scheme"] = "${login['scheme']}"'),
    );
    expect(login['audience'], 'https://api.example');
    expect(login['scopes'], contains('offline_access'));
    expect(sdk.methods, contains('credentialsManager#saveCredentials'));
  });

  test('a cancelled login is no error, a failed one is', () async {
    sdk.answers['webAuth#login'] = _error('a0.authentication_canceled');
    expect(await client.signIn(), isFalse);
    sdk.answers['webAuth#login'] = _error('a0.browser_not_available');
    await expectLater(client.signIn(), throwsException);
  });

  test('restores the sign-in kept on the device', () async {
    sdk.answers['credentialsManager#hasValidCredentials'] = false;
    expect(await client.restore(), isNull);

    sdk.answers['credentialsManager#hasValidCredentials'] = true;
    sdk.answers['credentialsManager#user'] = _credentials['userProfile'];
    expect((await client.restore())?.firstName, 'Sam');
    expect(sdk.methods, isNot(contains('credentialsManager#getCredentials')));
  });

  test('hands out tokens that last a little longer', () async {
    sdk.answers['credentialsManager#getCredentials'] = _credentials;
    expect(await client.accessToken(), 'access');
    expect(sdk.argumentsOf('credentialsManager#getCredentials')['minTtl'], 60);
  });

  test('tells a missing connection from a sign-in that ended', () async {
    sdk.answers['credentialsManager#getCredentials'] = _error('RENEW_FAILED', retryable: true);
    await expectLater(client.accessToken(), throwsA(isA<http.ClientException>()));
    sdk.answers['credentialsManager#getCredentials'] = _error('RENEW_FAILED');
    await expectLater(client.accessToken(), throwsA(isNot(isA<http.ClientException>())));
  });

  test('signing out forgets the tokens, also when the browser tab is closed early', () async {
    sdk.answers['credentialsManager#clearCredentials'] = true;
    await client.signOut();
    expect(sdk.methods, ['webAuth#logout', 'credentialsManager#clearCredentials']);

    sdk.calls.clear();
    sdk.answers['webAuth#logout'] = _error('a0.authentication_canceled');
    await client.signOut();
    expect(sdk.methods, ['webAuth#logout', 'credentialsManager#clearCredentials']);
  });
}
