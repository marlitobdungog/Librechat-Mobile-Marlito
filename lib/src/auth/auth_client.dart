import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:flutter/foundation.dart';

import '../api/browser_user_agent.dart';
import 'auth_models.dart';
import 'session_store.dart';

/// Owns the LibreChat session for one server: login, the rotating refresh
/// cookie, the short-lived access token, and the [api] client every other
/// feature uses.
///
/// Rules from the API spike (LibreChat bb78404):
/// * The refresh token is an httpOnly cookie that rotates on every
///   `POST /api/auth/refresh`. A replaced cookie still works for 60 s, then
///   returns 401. So refreshes run one at a time (concurrent callers share
///   the in-flight one) and the jar always keeps the newest cookie.
/// * 401/403 from refresh means the session is over: clear it and log in
///   again. A network error does not; the cookie is kept.
/// * Every request sends a Chrome-like User-Agent and no Origin header.
class AuthClient {
  AuthClient({
    required this.baseUrl,
    required CookieJar cookieJar,
    required this._sessionStore,
    HttpClientAdapter? httpClientAdapter,
    DateTime Function()? clock,
    this.refreshSkew = const Duration(seconds: 60),
  }) : _cookieJar = cookieJar,
       _clock = clock ?? DateTime.now {
    final options = BaseOptions(
      baseUrl: baseUrl.toString(),
      headers: {'User-Agent': kBrowserUserAgent},
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    );
    // Auth calls: carry the cookie jar, inspect every non-5xx status.
    _authDio = Dio(
      options.copyWith(validateStatus: (s) => s != null && s < 500),
    )..interceptors.add(CookieManager(cookieJar));
    // App calls: bearer token, auto-refresh, one retry on 401. They don't
    // need the refresh cookie, so they don't get the jar.
    api = Dio(options)..interceptors.add(_BearerInterceptor(this));
    if (httpClientAdapter != null) {
      _authDio.httpClientAdapter = httpClientAdapter;
      api.httpClientAdapter = httpClientAdapter;
    }
  }

  final Uri baseUrl;
  final Duration refreshSkew;
  final CookieJar _cookieJar;
  final SessionStore _sessionStore;
  final DateTime Function() _clock;

  late final Dio _authDio;

  /// Use this for every authenticated LibreChat call.
  late final Dio api;

  final ValueNotifier<AuthState> state = ValueNotifier(const SignedOut());

  String? _accessToken;
  DateTime? _accessTokenExpiry;
  Future<String>? _inflightRefresh;

  /// Current access token, if any. Exposed for SSE clients that build their
  /// own request.
  String? get accessToken => _accessToken;

  /// Public login options. No auth needed.
  Future<LoginOptions> fetchLoginOptions() async {
    final res = await _authDio.get<dynamic>('/api/config');
    final data = res.data;
    if (res.statusCode == 200 && data is Map) {
      return LoginOptions.fromJson(data.cast<String, dynamic>());
    }
    throw AuthException(
      'Could not read server config.',
      statusCode: res.statusCode,
    );
  }

  /// Signs in with email and password. If the account has 2FA, throws
  /// [TwoFactorRequiredException]; finish with [verifyTwoFactor].
  Future<LibreChatUser> login(String email, String password) async {
    // A stale refresh cookie from an earlier session must not linger.
    await _cookieJar.deleteAll();
    final res = await _authDio.post<dynamic>(
      '/api/auth/login',
      data: {'email': email.trim(), 'password': password},
    );
    final data = res.data;
    if (res.statusCode == 200 && data is Map) {
      if (data['twoFAPending'] == true) {
        throw TwoFactorRequiredException((data['tempToken'] ?? '').toString());
      }
      if (data['twoFASetupRequired'] == true) {
        throw const AuthException(
          'Your server requires two-factor authentication. Set it up in '
          'LibreChat on the web first, then sign in here.',
        );
      }
    }
    return _completeSignIn(res, fallback: 'Login failed.');
  }

  /// Second step of a 2FA sign-in: the 6-digit code from the authenticator
  /// app, or a backup code when [isBackupCode] is true.
  /// `POST /api/auth/2fa/verify-temp` answers like login: token, user and
  /// the refresh cookie.
  Future<LibreChatUser> verifyTwoFactor(
    String tempToken,
    String code, {
    bool isBackupCode = false,
  }) async {
    final clean = isBackupCode
        ? code.trim()
        : code.replaceAll(RegExp(r'\s'), '');
    final res = await _authDio.post<dynamic>(
      '/api/auth/2fa/verify-temp',
      data: {
        'tempToken': tempToken,
        if (isBackupCode) 'backupCode': clean else 'token': clean,
      },
    );
    return _completeSignIn(res, fallback: 'That code did not work.');
  }

  Future<LibreChatUser> _completeSignIn(
    Response<dynamic> res, {
    required String fallback,
  }) async {
    final data = res.data;
    if (res.statusCode == 200 && data is Map) {
      final token = data['token'];
      final user = data['user'];
      if (token is String && token.isNotEmpty && user is Map) {
        final parsed = LibreChatUser.fromJson(user.cast<String, dynamic>());
        _setAccessToken(token);
        await _sessionStore.write(
          StoredSession(serverUrl: baseUrl, user: parsed),
        );
        state.value = SignedIn(parsed);
        return parsed;
      }
    }
    throw AuthException(
      _messageFrom(data) ?? fallback,
      statusCode: res.statusCode,
    );
  }

  /// Restores a saved session at app start. Returns the resulting state.
  /// A network failure keeps the saved user signed in; the next API call
  /// retries the refresh.
  Future<AuthState> restore() async {
    final saved = await _sessionStore.read();
    if (saved == null || saved.serverUrl != baseUrl) {
      state.value = const SignedOut();
      return state.value;
    }
    state.value = SignedIn(saved.user);
    try {
      await refresh();
    } on SessionExpiredException {
      // _endSession already set SignedOut.
    } on DioException {
      // Offline or server down: keep the cookie and the saved user.
    }
    return state.value;
  }

  /// Gets a new access token with the refresh cookie. Concurrent callers
  /// share one request, so the cookie is never rotated twice in parallel.
  Future<String> refresh() => _inflightRefresh ??= _doRefresh().whenComplete(
    () => _inflightRefresh = null,
  );

  Future<String> _doRefresh() async {
    final res = await _authDio.post<dynamic>('/api/auth/refresh');
    final data = res.data;
    if (res.statusCode == 200 && data is Map && data['token'] is String) {
      _setAccessToken(data['token'] as String);
      final user = data['user'];
      if (user is Map) {
        final parsed = LibreChatUser.fromJson(user.cast<String, dynamic>());
        await _sessionStore.write(
          StoredSession(serverUrl: baseUrl, user: parsed),
        );
        state.value = SignedIn(parsed);
      }
      return _accessToken!;
    }
    // 401/403, or older servers' 200 "Refresh token not provided" text:
    // the session is gone.
    if (res.statusCode == 401 ||
        res.statusCode == 403 ||
        res.statusCode == 200) {
      final reason = _messageFrom(data) ?? 'Your session has expired.';
      await _endSession(reason: reason);
      throw SessionExpiredException(reason, statusCode: res.statusCode);
    }
    throw AuthException(
      _messageFrom(data) ?? 'Could not refresh session.',
      statusCode: res.statusCode,
    );
  }

  /// Logs out on the server (best effort) and clears everything local.
  Future<void> logout() async {
    final token = _accessToken;
    if (token != null) {
      try {
        await _authDio.post<dynamic>(
          '/api/auth/logout',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
      } on DioException {
        // Still clear locally.
      }
    }
    await _endSession();
  }

  bool get _tokenUsable {
    final expiry = _accessTokenExpiry;
    if (_accessToken == null) return false;
    if (expiry == null) return true;
    return _clock().add(refreshSkew).isBefore(expiry);
  }

  Future<String> _validToken() async =>
      _tokenUsable ? _accessToken! : await refresh();

  void _setAccessToken(String token) {
    _accessToken = token;
    _accessTokenExpiry = jwtExpiry(token);
  }

  Future<void> _endSession({String? reason}) async {
    _accessToken = null;
    _accessTokenExpiry = null;
    await _cookieJar.deleteAll();
    await _sessionStore.clear();
    state.value = SignedOut(reason: reason);
  }

  static String? _messageFrom(Object? data) {
    if (data is Map && data['message'] is String) {
      return data['message'] as String;
    }
    if (data is String && data.trim().isNotEmpty) return data.trim();
    return null;
  }
}

/// Reads `exp` from a JWT without verifying it. Null if absent or malformed.
@visibleForTesting
DateTime? jwtExpiry(String token) {
  final parts = token.split('.');
  if (parts.length != 3) return null;
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final exp = payload is Map ? payload['exp'] : null;
    if (exp is num) {
      return DateTime.fromMillisecondsSinceEpoch(
        (exp * 1000).round(),
        isUtc: true,
      );
    }
  } catch (_) {}
  return null;
}

const _retriedKey = 'auth.retried';

class _BearerInterceptor extends Interceptor {
  _BearerInterceptor(this._client);
  final AuthClient _client;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      final token = await _client._validToken();
      options.headers['Authorization'] = 'Bearer $token';
      handler.next(options);
    } on AuthException catch (e) {
      handler.reject(DioException(requestOptions: options, error: e));
    } on DioException catch (e) {
      handler.reject(e);
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final req = err.requestOptions;
    if (err.response?.statusCode != 401 || req.extra[_retriedKey] == true) {
      return handler.next(err);
    }
    try {
      // If another call already refreshed while this one was in flight,
      // reuse its token instead of rotating the cookie again.
      final sent = (req.headers['Authorization'] as String?)?.substring(7);
      final current = _client._accessToken;
      final token = (current != null && current != sent)
          ? current
          : await _client.refresh();
      req.headers['Authorization'] = 'Bearer $token';
      req.extra[_retriedKey] = true;
      // A sent multipart body is used up; the retry needs a fresh copy.
      final body = req.data;
      if (body is FormData) req.data = body.clone();
      handler.resolve(await _client.api.fetch<dynamic>(req));
    } on AuthException catch (e) {
      handler.next(
        DioException(requestOptions: req, response: err.response, error: e),
      );
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}
