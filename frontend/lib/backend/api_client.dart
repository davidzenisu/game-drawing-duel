import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_client.dart';

/// A request the backend rejected.
class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  /// Whether the installed app is too old for the backend.
  bool get updateNeeded => statusCode == 426;

  @override
  String toString() => message;
}

/// The sign-in can't be used (right now): no token, or the backend rejected
/// it. Nothing is cleared: only the player signs out.
class SignInRequired implements Exception {
  const SignInRequired(this.message);

  final String message;

  @override
  String toString() => message;
}

/// JSON calls to the backend, authenticated with the signed-in account.
///
/// Throws [SignInRequired] when the sign-in is the problem, [ApiException] for
/// other rejected requests and [http.ClientException] without a connection.
class ApiClient {
  ApiClient({required String baseUrl, required this.auth, this.appVersion, http.Client? httpClient})
    : _baseUrl = baseUrl.trim().replaceFirst(RegExp(r'/+$'), ''),
      _http = httpClient ?? http.Client();

  final String _baseUrl;
  final AuthClient auth;
  final http.Client _http;

  /// The version of an installed app, sent along so the backend can refuse
  /// one that's too old for it ([ApiException.updateNeeded]). None for the
  /// web app, which always is the latest.
  final Future<String> Function()? appVersion;

  Future<String?> _readAppVersion() async {
    try {
      return await appVersion?.call();
    } catch (_) {
      // Not worth stopping the game for.
      return null;
    }
  }

  static const _timeout = Duration(seconds: 20);

  Future<Object?> get(String path) => _send('GET', path);

  Future<Object?> put(String path, Object body) => _send('PUT', path, body: body);

  Future<Object?> post(String path, [Object? body]) => _send('POST', path, body: body);

  Future<Object?> delete(String path) => _send('DELETE', path);

  Future<Object?> _send(String method, String path, {Object? body}) async {
    final String token;
    try {
      token = await auth.accessToken();
    } on http.ClientException {
      rethrow;
    } catch (error) {
      throw SignInRequired('Your sign-in expired ($error).');
    }
    final version = await _readAppVersion();
    final request = http.Request(method, Uri.parse('$_baseUrl$path'))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (version != null) request.headers['X-App-Version'] = version;
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    final response = await http.Response.fromStream(await _http.send(request).timeout(_timeout));
    final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = switch (decoded) {
        {'detail': String detail} => detail,
        // A list of problems, e.g. the rows of a content batch.
        {'detail': List<Object?> details}
            when details.isNotEmpty && details.every((d) => d is String) =>
          details.join('\n'),
        _ => null,
      };
      if (response.statusCode == 401) {
        throw SignInRequired(
          'The server rejected your sign-in: ${detail ?? 'status ${response.statusCode}'}.',
        );
      }
      throw ApiException(
        response.statusCode,
        detail ?? 'Request failed with status ${response.statusCode}.',
      );
    }
    return decoded;
  }
}
