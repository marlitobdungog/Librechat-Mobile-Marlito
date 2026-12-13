import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:librechat_mobile/data/services/auth_api.dart';
import 'package:librechat_mobile/data/services/librechat_http.dart';

import 'helpers.dart';

AuthApi apiWith(MockClientHandler handler) => AuthApi(
  LibreChatHttp(
    baseUrl: Uri.parse('https://chat.example.com'),
    client: MockClient(handler),
  ),
);

void main() {
  group('extractRefreshToken', () {
    test('finds refreshToken among several cookies with Expires commas', () {
      final res = http.Response(
        '',
        200,
        headers: {'set-cookie': setCookies('abc.def.ghi')},
      );
      expect(AuthApi.extractRefreshToken(res), 'abc.def.ghi');
    });

    test('returns null when the cookie is absent or cleared', () {
      expect(
        AuthApi.extractRefreshToken(
          http.Response(
            '',
            200,
            headers: {'set-cookie': 'session_hint=; Path=/'},
          ),
        ),
        isNull,
      );
      expect(
        AuthApi.extractRefreshToken(
          http.Response(
            '',
            200,
            headers: {'set-cookie': 'refreshToken=; Path=/'},
          ),
        ),
        isNull,
      );
      expect(AuthApi.extractRefreshToken(http.Response('', 200)), isNull);
    });
  });

  group('login', () {
    test('sends browser UA, no Origin, and returns tokens and user', () async {
      late http.Request seen;
      final api = apiWith((req) async {
        seen = req;
        return jsonResponse(
          {'token': 'access', 'user': userJson},
          headers: {'set-cookie': setCookies('r1')},
        );
      });
      final result = await api.login('spike@example.com', 'pw');
      expect(seen.url.toString(), 'https://chat.example.com/api/auth/login');
      expect(seen.headers['User-Agent'], kBrowserUserAgent);
      expect(seen.headers.containsKey('Origin'), isFalse);
      expect(result.accessToken, 'access');
      expect(result.refreshToken, 'r1');
      expect(result.user.displayName, 'Spike');
    });

    test('401 means invalid credentials', () async {
      final api = apiWith(
        (_) async =>
            jsonResponse({'message': 'Incorrect password.'}, status: 401),
      );
      await expectLater(
        api.login('a@b.c', 'x'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.kind,
            'kind',
            AuthErrorKind.invalidCredentials,
          ),
        ),
      );
    });

    test('twoFAPending is reported as unsupported 2FA', () async {
      final api = apiWith(
        (_) async => jsonResponse({'twoFAPending': true, 'tempToken': 't'}),
      );
      await expectLater(
        api.login('a@b.c', 'x'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.kind,
            'kind',
            AuthErrorKind.twoFactorRequired,
          ),
        ),
      );
    });

    test('non-JSON error page is a network error', () async {
      final api = apiWith(
        (_) async => http.Response('<html>Bad gateway</html>', 502),
      );
      await expectLater(
        api.login('a@b.c', 'x'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.kind,
            'kind',
            AuthErrorKind.network,
          ),
        ),
      );
    });

    test('socket failure is a network error', () async {
      final api = apiWith((_) async => throw http.ClientException('no route'));
      await expectLater(
        api.login('a@b.c', 'x'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.kind,
            'kind',
            AuthErrorKind.network,
          ),
        ),
      );
    });
  });

  group('refresh', () {
    test('sends the cookie and returns the rotated token', () async {
      late http.Request seen;
      final api = apiWith((req) async {
        seen = req;
        return jsonResponse(
          {'token': 'a2'},
          headers: {'set-cookie': setCookies('r2')},
        );
      });
      final result = await api.refresh('r1');
      expect(seen.method, 'POST');
      expect(seen.headers['Cookie'], 'refreshToken=r1');
      expect(result.accessToken, 'a2');
      expect(result.refreshToken, 'r2');
    });

    test(
      'HTTP 200 plain text "Refresh token not provided" is session expired',
      () async {
        final api = apiWith(
          (_) async => http.Response('Refresh token not provided', 200),
        );
        await expectLater(
          api.refresh('r1'),
          throwsA(
            isA<AuthException>().having(
              (e) => e.kind,
              'kind',
              AuthErrorKind.sessionExpired,
            ),
          ),
        );
      },
    );

    test('401 is session expired', () async {
      final api = apiWith(
        (_) async => http.Response(
          'Refresh token expired or not found for this user',
          401,
        ),
      );
      await expectLater(
        api.refresh('r1'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.kind,
            'kind',
            AuthErrorKind.sessionExpired,
          ),
        ),
      );
    });
  });
}
