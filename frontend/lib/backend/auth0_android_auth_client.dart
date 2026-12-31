import 'package:auth0_flutter/auth0_flutter.dart';
import 'package:http/http.dart' as http;

import 'auth_client.dart';

/// [AuthClient] for the Android app, backed by Auth0 Universal Login.
///
/// The login opens in a browser tab over the app and returns to it through
/// a link with the app's own scheme. Auth0's SDK keeps the tokens encrypted on
/// the device and renews them.
class Auth0AndroidAuthClient implements AuthClient {
  Auth0AndroidAuthClient({required String domain, required String clientId, required this.audience})
    : _auth0 = Auth0(domain, clientId);

  /// Identifier of the Auth0 API the access tokens are for.
  final String audience;
  final Auth0 _auth0;

  /// With `offline_access`, for a refresh token: there's no login page in the
  /// background to ask for the next access token, as on the web.
  static const _scopes = {'openid', 'profile', 'email', 'offline_access'};

  /// How long an access token has to last, in seconds, so it doesn't expire
  /// on its way to the backend.
  static const _minTtl = 60;

  /// The scheme of the link back to the app, as in `android/app/build.gradle.kts`.
  ///
  /// Not `https`: the phone has to verify such a link first (Android App
  /// Links). Where that fails, the login ends on a "Not found" page.
  static const _scheme = 'com.luvdav.drawing';

  WebAuthentication get _login => _auth0.webAuthentication(scheme: _scheme);

  @override
  Future<AuthProfile?> restore() async {
    final credentials = _auth0.credentialsManager;
    // Without asking Auth0, so it works offline too.
    if (!await credentials.hasValidCredentials()) return null;
    final user = await credentials.user();
    return AuthProfile(givenName: user?.givenName, name: user?.name, nickname: user?.nickname);
  }

  @override
  Future<bool> signIn() async {
    try {
      await _login.login(audience: audience, scopes: _scopes);
      return true;
    } on WebAuthenticationException catch (error) {
      if (error.isUserCancelledException) return false;
      rethrow;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _login.logout();
    } on WebAuthenticationException catch (error) {
      if (!error.isUserCancelledException) rethrow;
      // The browser tab was closed early: sign out of the app all the same.
      await _auth0.credentialsManager.clearCredentials();
    }
  }

  @override
  Future<String> accessToken() async {
    try {
      return (await _auth0.credentialsManager.credentials(minTtl: _minTtl)).accessToken;
    } on CredentialsManagerException catch (error) {
      // No connection to renew the token: the sign-in itself is fine.
      if (error.isRetryable) throw http.ClientException('No connection to the sign-in');
      rethrow;
    }
  }
}
