/// The profile of the signed-in account, as the identity provider reports it.
class AuthProfile {
  const AuthProfile({this.givenName, this.name, this.nickname});

  final String? givenName;
  final String? name;
  final String? nickname;

  /// The best guess for a first name.
  String get firstName {
    for (final candidate in [givenName, name?.split(' ').first, nickname]) {
      if (candidate != null && candidate.trim().isNotEmpty) return candidate.trim();
    }
    return '';
  }
}

/// Signing in with the identity provider and handing out access tokens.
abstract class AuthClient {
  /// Restores a previous sign-in, or returns `null` if there is none.
  Future<AuthProfile?> restore();

  /// Starts the sign-in. Reuses the identity provider's session if there is
  /// one: after [signOut], it asks for the login again.
  ///
  /// Whether you're signed in now, ready for [restore]: not if you cancelled
  /// it, or if it leaves the app (redirect), which then starts again.
  Future<bool> signIn();

  /// Ends the sign-in, which may leave the app (redirect).
  Future<void> signOut();

  /// A valid access token for the backend. Throws a `ClientException` if
  /// only the connection is missing, anything else if the sign-in can't be
  /// used any more.
  Future<String> accessToken();
}
