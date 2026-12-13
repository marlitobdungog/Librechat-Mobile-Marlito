import 'dart:convert';

import 'package:http/http.dart' as http;

/// A JWT with the given expiry (signature is fake; the app never verifies it).
String fakeJwt({Duration expiresIn = const Duration(minutes: 15)}) {
  String b64(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  return '${b64({'alg': 'HS256'})}.${b64({'id': 'u1', 'exp': exp})}.sig';
}

/// LibreChat-style login/refresh `Set-Cookie` header (several cookies joined
/// by commas, with `Expires` dates that contain commas themselves).
String setCookies(String refreshToken) =>
    'refreshToken=$refreshToken; Path=/; Expires=Sun, 20 Dec 2026 15:30:16 GMT; HttpOnly; SameSite=Strict, '
    'token_provider=librechat; Path=/; Expires=Sun, 20 Dec 2026 15:30:16 GMT; HttpOnly; SameSite=Strict, '
    'session_hint=1797780616582~%3Aabc; Path=/; Expires=Sun, 20 Dec 2026 15:30:16 GMT; SameSite=Strict';

const userJson = {
  '_id': 'u1',
  'id': 'u1',
  'name': 'Spike',
  'username': 'spike',
  'email': 'spike@example.com',
  'role': 'USER',
};

http.Response jsonResponse(
  Object body, {
  int status = 200,
  Map<String, String> headers = const {},
}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json', ...headers},
);
