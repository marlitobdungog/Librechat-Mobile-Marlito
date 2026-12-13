import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/models/user.dart';
import 'librechat_http.dart';

enum AuthErrorKind {
  /// Wrong email or password.
  invalidCredentials,

  /// The account has two-factor auth on; v1 of the app does not support it.
  twoFactorRequired,

  /// The refresh token is missing, expired, rotated out or revoked.
  sessionExpired,

  /// Too many attempts (HTTP 429).
  rateLimited,

  /// Server refused the client (ban, `Illegal request`, cross-site guard).
  rejected,

  /// Could not reach the server or got something that is not LibreChat.
  network,

  /// Any other unexpected server response.
  server,
}

class AuthException implements Exception {
  const AuthException(this.kind, [this.message]);

  final AuthErrorKind kind;
  final String? message;

  @override
  String toString() =>
      'AuthException($kind${message == null ? '' : ': $message'})';
}

class LoginResult {
  const LoginResult({
    required this.accessToken,
    required this.refreshToken,
    required this.user,
  });

  final String accessToken;
  final String refreshToken;
  final User user;
}

class RefreshResult {
  const RefreshResult({required this.accessToken, this.refreshToken});

  final String accessToken;

  /// The rotated refresh token, or null if the server did not send a new one.
  final String? refreshToken;
}

/// Raw calls to LibreChat's `/api/auth/*` and `/api/user` (pinned to upstream
/// bb78404, verified against a live instance on 2026-12-13).
///
/// Holds no state; see `AuthRepository` for session handling.
class AuthApi {
  AuthApi(this._http);

  final LibreChatHttp _http;

  static const _refreshCookie = 'refreshToken';

  /// `POST /api/auth/login`. The refresh token arrives only as an httpOnly
  /// `Set-Cookie`, so it is read from the response headers.
  Future<LoginResult> login(String email, String password) async {
    final res = await _guard(
      () => _http.send(
        'POST',
        '/api/auth/login',
        jsonBody: {'email': email, 'password': password},
      ),
    );
    final body = _tryJson(res.body);

    if (res.statusCode == 200 && body is Map<String, dynamic>) {
      if (body['twoFAPending'] == true) {
        throw const AuthException(AuthErrorKind.twoFactorRequired);
      }
      final token = body['token'];
      final user = body['user'];
      final refresh = extractRefreshToken(res);
      if (token is String && user is Map<String, dynamic> && refresh != null) {
        return LoginResult(
          accessToken: token,
          refreshToken: refresh,
          user: User.fromJson(user),
        );
      }
      throw const AuthException(
        AuthErrorKind.server,
        'Login response was missing the token or refresh cookie',
      );
    }
    throw _errorFor(
      res,
      body,
      onUnauthorized: AuthErrorKind.invalidCredentials,
    );
  }

  /// `POST /api/auth/refresh` with the refresh cookie.
  ///
  /// Success is a JSON body with `token`. LibreChat answers a missing cookie
  /// with HTTP 200 and the plain text `Refresh token not provided`, so the
  /// status code alone is not enough.
  Future<RefreshResult> refresh(String refreshToken) async {
    final res = await _guard(
      () => _http.send(
        'POST',
        '/api/auth/refresh',
        headers: {'Cookie': '$_refreshCookie=$refreshToken'},
      ),
    );
    final body = _tryJson(res.body);
    if (res.statusCode == 200 && body is Map<String, dynamic>) {
      final token = body['token'];
      if (token is String && token.isNotEmpty) {
        return RefreshResult(
          accessToken: token,
          refreshToken: extractRefreshToken(res),
        );
      }
      if (body['twoFAPending'] == true) {
        throw const AuthException(AuthErrorKind.twoFactorRequired);
      }
    }
    if (res.statusCode == 200 ||
        res.statusCode == 401 ||
        res.statusCode == 403) {
      throw AuthException(AuthErrorKind.sessionExpired, _messageOf(res, body));
    }
    throw _errorFor(res, body);
  }

  /// `POST /api/auth/logout`. Best effort: callers clear local state anyway.
  Future<void> logout({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _guard(
      () => _http.send(
        'POST',
        '/api/auth/logout',
        headers: {
          'Authorization': 'Bearer $accessToken',
          'Cookie': '$_refreshCookie=$refreshToken',
        },
      ),
    );
  }

  /// `GET /api/user`.
  Future<User> me(String accessToken) async {
    final res = await _guard(
      () => _http.send(
        'GET',
        '/api/user',
        headers: {'Authorization': 'Bearer $accessToken'},
      ),
    );
    final body = _tryJson(res.body);
    if (res.statusCode == 200 && body is Map<String, dynamic>) {
      return User.fromJson(body);
    }
    throw _errorFor(res, body, onUnauthorized: AuthErrorKind.sessionExpired);
  }

  /// Reads `refreshToken=<value>` from the response's `Set-Cookie` headers.
  /// Returns null when absent or when the server clears it.
  static String? extractRefreshToken(http.BaseResponse res) {
    final cookies = res.headersSplitValues['set-cookie'] ?? const <String>[];
    for (final cookie in cookies) {
      final pair = cookie.split(';').first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      if (pair.substring(0, eq).trim() != _refreshCookie) continue;
      final value = pair.substring(eq + 1).trim();
      return value.isEmpty ? null : value;
    }
    return null;
  }

  static Future<http.Response> _guard(
    Future<http.Response> Function() call,
  ) async {
    try {
      return await call();
    } on AuthException {
      rethrow;
    } catch (e) {
      throw AuthException(AuthErrorKind.network, e.toString());
    }
  }

  static Object? _tryJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  static String? _messageOf(http.Response res, Object? body) {
    final message = body is Map ? body['message'] : null;
    if (message is String) return message;
    final text = res.body.trim();
    if (text.isEmpty || text.length > 300) return null;
    return text;
  }

  static AuthException _errorFor(
    http.Response res,
    Object? body, {
    AuthErrorKind onUnauthorized = AuthErrorKind.server,
  }) {
    final message = _messageOf(res, body);
    if (res.body.contains('Illegal request')) {
      return AuthException(AuthErrorKind.rejected, message);
    }
    switch (res.statusCode) {
      case 401:
      case 404 when onUnauthorized == AuthErrorKind.invalidCredentials:
      case 422 when onUnauthorized == AuthErrorKind.invalidCredentials:
        return AuthException(onUnauthorized, message);
      case 403:
        return AuthException(AuthErrorKind.rejected, message);
      case 429:
        return AuthException(AuthErrorKind.rateLimited, message);
    }
    if (body == null) {
      // Not JSON: likely a proxy page or not a LibreChat server at all.
      return AuthException(
        AuthErrorKind.network,
        'Unexpected response (HTTP ${res.statusCode})',
      );
    }
    return AuthException(AuthErrorKind.server, message);
  }
}
