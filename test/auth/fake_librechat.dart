import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// In-memory stand-in for LibreChat's auth routes, modelled on what the
/// spike observed on bb78404: rotating refresh cookie with a 60 s grace
/// window, 15 min JWTs, UA check on /api/agents/*.
class FakeLibreChat implements HttpClientAdapter {
  FakeLibreChat({required this.now});

  DateTime Function() now;
  final Duration grace = const Duration(seconds: 60);
  final Duration accessTtl = const Duration(minutes: 15);

  String email = 'me@example.com';
  String password = 'pw';
  bool twoFA = false;

  /// refresh token -> time it was replaced (null while current).
  final Map<String, DateTime?> refreshTokens = {};
  final Set<String> accessTokens = {};
  int _seq = 0;
  int refreshCalls = 0;
  int loginCalls = 0;
  int logoutCalls = 0;
  final List<RequestOptions> requests = [];

  /// Delay on /api/auth/refresh so tests can race callers.
  Duration refreshDelay = Duration.zero;

  String _jwt(DateTime exp) {
    String b64(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    return '${b64({'alg': 'HS256'})}.${b64({'id': 'u1', 'exp': exp.millisecondsSinceEpoch ~/ 1000, 'n': _seq++})}.sig';
  }

  String issueAccess() {
    final t = _jwt(now().add(accessTtl));
    accessTokens.add(t);
    return t;
  }

  String issueRefresh() {
    final t = 'rt${_seq++}';
    refreshTokens[t] = null;
    return t;
  }

  bool accessValid(String? header) {
    if (header == null || !header.startsWith('Bearer ')) return false;
    final t = header.substring(7);
    if (!accessTokens.contains(t)) return false;
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(t.split('.')[1]))),
    ) as Map;
    return now().millisecondsSinceEpoch ~/ 1000 < (payload['exp'] as int);
  }

  String? cookieValue(RequestOptions o, String name) {
    final raw = o.headers['cookie'] ?? o.headers['Cookie'];
    if (raw == null) return null;
    for (final part in raw.toString().split(';')) {
      final kv = part.trim().split('=');
      if (kv.length == 2 && kv[0] == name) return kv[1];
    }
    return null;
  }

  static const _user = {
    '_id': 'u1',
    'id': 'u1',
    'email': 'me@example.com',
    'name': 'Me',
    'username': 'me',
    'role': 'USER',
  };

  ResponseBody _json(int status, Object body, {List<String>? setCookie}) {
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        'set-cookie': ?setCookie,
      },
    );
  }

  List<String> _cookie(String rt) => [
    'refreshToken=$rt; Path=/; HttpOnly; SameSite=Strict; Max-Age=604800',
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    switch (options.path) {
      case '/api/config':
        return _json(200, {
          'emailLoginEnabled': true,
          'registrationEnabled': false,
          'socialLoginEnabled': false,
          'appTitle': 'LibreChat',
        });
      case '/api/auth/login':
        loginCalls++;
        final body = options.data as Map;
        if (body['email'] != email || body['password'] != password) {
          // Live bb78404 answers 404 here, not 401.
          return _json(404, {'message': 'Incorrect password.'});
        }
        if (twoFA) return _json(200, {'twoFAPending': true, 'tempToken': 't'});
        return _json(200, {
          'token': issueAccess(),
          'user': _user,
        }, setCookie: _cookie(issueRefresh()));
      case '/api/auth/2fa/verify-temp':
        final body = options.data as Map;
        if (body['tempToken'] != 't') {
          return _json(401, {'message': 'Invalid or expired temporary token'});
        }
        if (body['token'] != '123456' && body['backupCode'] != 'backup-1') {
          return _json(401, {'message': 'Invalid 2FA code or backup code'});
        }
        return _json(200, {
          'token': issueAccess(),
          'user': _user,
        }, setCookie: _cookie(issueRefresh()));
      case '/api/auth/refresh':
        refreshCalls++;
        final rt = cookieValue(options, 'refreshToken');
        if (refreshDelay > Duration.zero) await Future.delayed(refreshDelay);
        if (rt == null) {
          return _json(401, {'message': 'Refresh token not provided'});
        }
        if (!refreshTokens.containsKey(rt) ||
            (refreshTokens[rt] != null &&
                now().difference(refreshTokens[rt]!) > grace)) {
          return _json(401, {
            'message': 'Refresh token expired or not found for this user',
          });
        }
        refreshTokens[rt] ??= now();
        return _json(200, {
          'token': issueAccess(),
          'user': _user,
        }, setCookie: _cookie(issueRefresh()));
      case '/api/auth/logout':
        logoutCalls++;
        refreshTokens.clear();
        return _json(200, {'message': 'Logout successful'});
      case '/api/user':
        if (!accessValid(options.headers['Authorization'] as String?)) {
          return _json(401, {'message': 'Unauthorized'});
        }
        return _json(200, _user);
      case '/api/agents':
        if (!(options.headers['User-Agent'] as String? ?? '').contains(
          'Chrome/',
        )) {
          return ResponseBody.fromString(
            'event: error\ndata: {"message":"Illegal request"}\n\n',
            200,
          );
        }
        if (!accessValid(options.headers['Authorization'] as String?)) {
          return _json(401, {'message': 'Unauthorized'});
        }
        return _json(200, {'object': 'list', 'data': []});
    }
    return _json(404, {'message': 'not found'});
  }

  @override
  void close({bool force = false}) {}
}
