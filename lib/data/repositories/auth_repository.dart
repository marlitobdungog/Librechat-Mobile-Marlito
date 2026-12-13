import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/user.dart';
import '../services/auth_api.dart';
import '../services/librechat_http.dart';
import '../services/token_store.dart';

enum AuthStatus {
  /// Restoring a saved session at launch.
  restoring,

  /// No session; show the login screen.
  signedOut,

  /// A saved session exists but the server could not be reached.
  unreachable,

  signedIn,
}

typedef HttpFactory = LibreChatHttp Function(Uri baseUrl);

/// Owns the session: login, restore, refresh, logout, and authorized requests.
///
/// Refresh rules, from the live spike against LibreChat bb78404:
/// - The refresh token rotates on every refresh, and a replaced token only
///   works for 60 s (`REFRESH_TOKEN_GRACE_MS`). So refreshes are serialized:
///   concurrent callers share one in-flight refresh, and the new token is
///   saved before anyone uses the new access token.
/// - Access tokens last 15 min by default; they are refreshed 60 s early and
///   again once on any 401.
class AuthRepository extends ChangeNotifier {
  AuthRepository({required this._store, HttpFactory? httpFactory})
    : _httpFactory = httpFactory ?? ((uri) => LibreChatHttp(baseUrl: uri));

  final TokenStore _store;
  final HttpFactory _httpFactory;

  AuthStatus _status = AuthStatus.restoring;
  User? _user;
  Uri? _serverUrl;
  LibreChatHttp? _http;
  AuthApi? _api;
  String? _accessToken;
  String? _refreshToken;
  Future<String>? _inFlightRefresh;

  /// Bumped on sign-in/sign-out so a late refresh can't revive an old session.
  int _generation = 0;

  /// Set when the session ended by itself (expired or revoked).
  AuthException? _sessionEndReason;

  AuthStatus get status => _status;
  User? get user => _user;
  Uri? get serverUrl => _serverUrl;
  AuthException? get sessionEndReason => _sessionEndReason;

  /// The configured HTTP wrapper; only valid while signed in.
  LibreChatHttp get client {
    final h = _http;
    if (h == null) throw StateError('Not signed in');
    return h;
  }

  Future<String?> lastServerUrl() => _store.readLastServerUrl();

  /// Restores a saved session at launch.
  Future<void> restore() async {
    _setStatus(AuthStatus.restoring);
    final saved = await _store.read();
    if (saved == null) {
      _setStatus(AuthStatus.signedOut);
      return;
    }
    _connect(Uri.parse(saved.serverUrl));
    _refreshToken = saved.refreshToken;
    final gen = ++_generation;
    try {
      final token = await refreshAccessToken();
      final user = await _api!.me(token);
      if (gen != _generation) return;
      _user = user;
      _setStatus(AuthStatus.signedIn);
    } on AuthException catch (e) {
      if (gen != _generation) return;
      if (e.kind == AuthErrorKind.network) {
        // Keep the saved token; the user can retry when back online.
        _setStatus(AuthStatus.unreachable);
      } else {
        await _endSession(e);
      }
    }
  }

  /// Signs in with email and password. Throws [AuthException] on failure.
  Future<void> signIn({
    required Uri serverUrl,
    required String email,
    required String password,
  }) async {
    _connect(serverUrl);
    final gen = ++_generation;
    final result = await _api!.login(email.trim(), password);
    if (gen != _generation) return;
    _accessToken = result.accessToken;
    _refreshToken = result.refreshToken;
    _user = result.user;
    _sessionEndReason = null;
    await _store.write(
      StoredSession(
        serverUrl: serverUrl.toString(),
        refreshToken: result.refreshToken,
      ),
    );
    _setStatus(AuthStatus.signedIn);
  }

  /// Signs out locally, and tells the server when possible.
  Future<void> signOut() async {
    final api = _api;
    final access = _accessToken;
    final refresh = _refreshToken;
    _generation++;
    _clearLocal();
    await _store.clear();
    _setStatus(AuthStatus.signedOut);
    if (api != null && access != null && refresh != null) {
      try {
        await api.logout(accessToken: access, refreshToken: refresh);
      } on AuthException {
        // Local sign-out already happened.
      }
    }
  }

  /// A valid access token, refreshing first if it expires within 60 s.
  Future<String> validAccessToken() async {
    final token = _accessToken;
    if (token != null && !_expiresSoon(token)) return token;
    return refreshAccessToken();
  }

  /// Refreshes the access token. Concurrent callers share one request.
  Future<String> refreshAccessToken() {
    return _inFlightRefresh ??= _doRefresh().whenComplete(() {
      _inFlightRefresh = null;
    });
  }

  Future<String> _doRefresh() async {
    final api = _api;
    final refresh = _refreshToken;
    if (api == null || refresh == null) {
      throw const AuthException(AuthErrorKind.sessionExpired);
    }
    final gen = _generation;
    try {
      final result = await api.refresh(refresh);
      if (gen != _generation) {
        throw const AuthException(AuthErrorKind.sessionExpired);
      }
      final rotated = result.refreshToken;
      if (rotated != null && rotated != refresh) {
        _refreshToken = rotated;
        await _store.write(
          StoredSession(
            serverUrl: _serverUrl.toString(),
            refreshToken: rotated,
          ),
        );
      }
      _accessToken = result.accessToken;
      return result.accessToken;
    } on AuthException catch (e) {
      if (gen == _generation &&
          (e.kind == AuthErrorKind.sessionExpired ||
              e.kind == AuthErrorKind.twoFactorRequired)) {
        await _endSession(e);
      }
      rethrow;
    }
  }

  /// Sends an authorized request, refreshing and retrying once on 401.
  Future<http.Response> send(
    String method,
    String path, {
    Object? jsonBody,
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    var token = await validAccessToken();
    Future<http.Response> attempt(String t) => client.send(
      method,
      path,
      jsonBody: jsonBody,
      query: query,
      headers: {...?headers, 'Authorization': 'Bearer $t'},
    );
    var res = await attempt(token);
    if (res.statusCode == 401) {
      token = await refreshAccessToken();
      res = await attempt(token);
      if (res.statusCode == 401) {
        await _endSession(const AuthException(AuthErrorKind.sessionExpired));
      }
    }
    return res;
  }

  void _connect(Uri serverUrl) {
    if (_serverUrl == serverUrl && _http != null) return;
    _http?.close();
    _serverUrl = serverUrl;
    _http = _httpFactory(serverUrl);
    _api = AuthApi(_http!);
  }

  Future<void> _endSession(AuthException reason) async {
    _generation++;
    _clearLocal();
    _sessionEndReason = reason;
    await _store.clear();
    _setStatus(AuthStatus.signedOut);
  }

  void _clearLocal() {
    _accessToken = null;
    _refreshToken = null;
    _user = null;
    _inFlightRefresh = null;
  }

  void _setStatus(AuthStatus s) {
    _status = s;
    notifyListeners();
  }

  /// True when the JWT's `exp` is within 60 s (or unreadable).
  static bool _expiresSoon(String jwt) {
    final exp = jwtExpiry(jwt);
    if (exp == null) return true;
    return exp.isBefore(DateTime.now().add(const Duration(seconds: 60)));
  }

  @visibleForTesting
  static DateTime? jwtExpiry(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      final exp = payload is Map ? payload['exp'] : null;
      if (exp is! num) return null;
      return DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000);
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _http?.close();
    super.dispose();
  }
}
