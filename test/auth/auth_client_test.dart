import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/api/browser_user_agent.dart';
import 'package:librechat_mobile/src/auth/auth_client.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/auth/session_store.dart';

import 'fake_librechat.dart';

void main() {
  final base = Uri.parse('https://chat.example.com');
  late DateTime now;
  late FakeLibreChat server;
  late CookieJar jar;
  late MemorySessionStore store;

  AuthClient newClient() => AuthClient(
    baseUrl: base,
    cookieJar: jar,
    sessionStore: store,
    httpClientAdapter: server,
    clock: () => now,
  );

  setUp(() {
    now = DateTime.utc(2026, 12, 13, 12);
    server = FakeLibreChat(now: () => now);
    jar = CookieJar();
    store = MemorySessionStore();
  });

  Future<String?> storedRefreshCookie() async =>
      (await jar.loadForRequest(base))
          .where((c) => c.name == 'refreshToken')
          .map((c) => c.value)
          .firstOrNull;

  group('login', () {
    test('stores user, cookie and signs in', () async {
      final client = newClient();
      final user = await client.login('me@example.com', 'pw');
      expect(user.email, 'me@example.com');
      expect(client.state.value, isA<SignedIn>());
      expect(await storedRefreshCookie(), isNotNull);
      expect(store.session?.user.id, 'u1');
    });

    test('shows the server message on bad credentials', () async {
      final client = newClient();
      await expectLater(
        client.login('me@example.com', 'wrong'),
        throwsA(
          isA<AuthException>()
              .having((e) => e.message, 'message', 'Incorrect password.')
              .having((e) => e.statusCode, 'status', 404),
        ),
      );
      expect(client.state.value, isA<SignedOut>());
    });

    test('2FA: password step asks for a code', () async {
      server.twoFA = true;
      final client = newClient();
      await expectLater(
        client.login('me@example.com', 'pw'),
        throwsA(
          isA<TwoFactorRequiredException>().having(
            (e) => e.tempToken,
            'tempToken',
            't',
          ),
        ),
      );
      expect(client.state.value, isA<SignedOut>());
    });

    test('2FA: right code signs in and stores the refresh cookie', () async {
      server.twoFA = true;
      final client = newClient();
      try {
        await client.login('me@example.com', 'pw');
      } on TwoFactorRequiredException catch (e) {
        await client.verifyTwoFactor(e.tempToken, '123 456');
      }
      expect(client.state.value, isA<SignedIn>());
      expect(await storedRefreshCookie(), isNotNull);
      final sent = server.requests.last.data as Map;
      expect(sent['token'], '123456', reason: 'spaces stripped');
      await client.refresh(); // cookie from verify-temp works
    });

    test('2FA: backup code is sent as backupCode', () async {
      final client = newClient();
      await client.verifyTwoFactor('t', 'backup-1', isBackupCode: true);
      expect((server.requests.last.data as Map)['backupCode'], 'backup-1');
      expect(client.state.value, isA<SignedIn>());
    });

    test('2FA: wrong code shows the server message', () async {
      await expectLater(
        newClient().verifyTwoFactor('t', '000000'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'Invalid 2FA code or backup code',
          ),
        ),
      );
    });

    test('sends a browser User-Agent and no Origin header', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      await client.api.get<dynamic>('/api/agents');
      for (final r in server.requests) {
        expect(r.headers['User-Agent'], kBrowserUserAgent);
        expect(
          r.headers.keys.map((k) => k.toLowerCase()),
          isNot(contains('origin')),
        );
      }
    });

    test('reads login options from /api/config', () async {
      final opts = await newClient().fetchLoginOptions();
      expect(opts.emailLoginEnabled, isTrue);
      expect(opts.registrationEnabled, isFalse);
    });
  });

  group('refresh', () {
    test('rotates the cookie and keeps the newest', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      final first = await storedRefreshCookie();
      await client.refresh();
      final second = await storedRefreshCookie();
      expect(second, isNot(first));
      expect(
        server.refreshTokens[first],
        isNotNull,
        reason: 'old one replaced',
      );
      expect(server.refreshTokens[second], isNull, reason: 'new one current');
    });

    test('concurrent callers share one refresh request', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      server.refreshDelay = const Duration(milliseconds: 20);
      final tokens = await Future.wait(
        List.generate(5, (_) => client.refresh()),
      );
      expect(server.refreshCalls, 1);
      expect(tokens.toSet(), hasLength(1));
    });

    test(
      'expiring token triggers one refresh for parallel API calls',
      () async {
        final client = newClient();
        await client.login('me@example.com', 'pw');
        now = now.add(const Duration(minutes: 14, seconds: 30)); // inside skew
        server.refreshDelay = const Duration(milliseconds: 20);
        final results = await Future.wait(
          List.generate(4, (_) => client.api.get<dynamic>('/api/user')),
        );
        expect(results.every((r) => r.statusCode == 200), isTrue);
        expect(server.refreshCalls, 1);
      },
    );

    test('a 401 on an API call refreshes once and retries', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      server.accessTokens.clear(); // server forgot our access token
      final res = await client.api.get<dynamic>('/api/user');
      expect(res.statusCode, 200);
      expect(server.refreshCalls, 1);
    });

    test('dead refresh cookie signs out with a reason', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      server.refreshTokens.clear();
      await expectLater(
        client.refresh(),
        throwsA(isA<SessionExpiredException>()),
      );
      final state = client.state.value;
      expect(state, isA<SignedOut>());
      expect((state as SignedOut).reason, contains('expired'));
      expect(await storedRefreshCookie(), isNull);
      expect(store.session, isNull);
    });

    test(
      'API call surfaces SessionExpiredException when refresh fails',
      () async {
        final client = newClient();
        await client.login('me@example.com', 'pw');
        server.accessTokens.clear();
        server.refreshTokens.clear();
        await expectLater(
          client.api.get<dynamic>('/api/user'),
          throwsA(
            isA<DioException>().having(
              (e) => e.error,
              'error',
              isA<SessionExpiredException>(),
            ),
          ),
        );
        expect(client.state.value, isA<SignedOut>());
      },
    );

    test('a replaced cookie dies after the 60 s grace window', () async {
      // Documents the server behaviour that makes serialisation necessary.
      final client = newClient();
      await client.login('me@example.com', 'pw');
      final old = (await storedRefreshCookie())!;
      await client.refresh();
      now = now.add(const Duration(seconds: 61));
      await jar.saveFromResponse(base, [Cookie('refreshToken', old)]);
      await expectLater(
        client.refresh(),
        throwsA(isA<SessionExpiredException>()),
      );
    });
  });

  group('restore and logout', () {
    test('restore refreshes a saved session', () async {
      await newClient().login('me@example.com', 'pw');
      final relaunched = newClient(); // same jar and store, new process
      final state = await relaunched.restore();
      expect(state, isA<SignedIn>());
      expect(relaunched.accessToken, isNotNull);
    });

    test('restore with nothing saved is signed out', () async {
      expect(await newClient().restore(), isA<SignedOut>());
      expect(server.refreshCalls, 0);
    });

    test('restore ignores a session saved for another server', () async {
      await newClient().login('me@example.com', 'pw');
      final other = AuthClient(
        baseUrl: Uri.parse('https://other.example.com'),
        cookieJar: jar,
        sessionStore: store,
        httpClientAdapter: server,
        clock: () => now,
      );
      expect(await other.restore(), isA<SignedOut>());
    });

    test('logout tells the server and clears everything', () async {
      final client = newClient();
      await client.login('me@example.com', 'pw');
      await client.logout();
      expect(server.logoutCalls, 1);
      expect(client.state.value, isA<SignedOut>());
      expect(client.accessToken, isNull);
      expect(await storedRefreshCookie(), isNull);
      expect(store.session, isNull);
    });
  });

  test('jwtExpiry reads exp', () {
    final t = server.issueAccess();
    expect(jwtExpiry(t), now.add(const Duration(minutes: 15)));
    expect(jwtExpiry('not-a-jwt'), isNull);
  });
}
