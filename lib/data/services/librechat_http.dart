import 'dart:convert';

import 'package:http/http.dart' as http;

/// User-Agent sent on every request.
///
/// LibreChat rejects `/api/agents/*` calls whose User-Agent is not recognised
/// as a browser (`uaParser` middleware) with `Illegal request`, and logs a ban
/// violation for each one. Dart's default `Dart/x.y (dart:io)` fails, so the
/// app identifies as a mobile Chrome and appends its own product token.
const String kBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36 '
    'LibreChatMobile/0.1';

/// Thin wrapper over [http.Client] that resolves paths against the server
/// base URL and always sends [kBrowserUserAgent].
///
/// It never sends an `Origin` header: LibreChat's same-origin guard lets
/// requests without `Origin` or `Sec-Fetch-Site` through.
class LibreChatHttp {
  LibreChatHttp({required this.baseUrl, http.Client? client})
    : _client = client ?? http.Client();

  final Uri baseUrl;
  final http.Client _client;

  Uri resolve(String path, [Map<String, String>? query]) {
    final base = baseUrl.path.endsWith('/')
        ? baseUrl.path.substring(0, baseUrl.path.length - 1)
        : baseUrl.path;
    return baseUrl.replace(
      path: '$base$path',
      queryParameters: (query == null || query.isEmpty) ? null : query,
    );
  }

  Future<http.Response> send(
    String method,
    String path, {
    Map<String, String>? headers,
    Object? jsonBody,
    Map<String, String>? query,
  }) async {
    final request = http.Request(method, resolve(path, query));
    request.headers['User-Agent'] = kBrowserUserAgent;
    request.headers['Accept'] = 'application/json';
    if (headers != null) request.headers.addAll(headers);
    if (jsonBody != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(jsonBody);
    }
    final streamed = await _client.send(request);
    return http.Response.fromStream(streamed);
  }

  void close() => _client.close();
}
