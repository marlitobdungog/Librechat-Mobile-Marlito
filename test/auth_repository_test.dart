import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:librechat_mobile/data/repositories/auth_repository.dart';
import 'package:librechat_mobile/data/services/auth_api.dart';
import 'package:librechat_mobile/data/services/librechat_http.dart';
import 'package:librechat_mobile/data/services/token_store.dart';

import 'helpers.dart';

/// A fake LibreChat that rotates refresh tokens like the real one.
class FakeServer {
  int refreshCalls = 0;
  int rotation = 0;
  String currentRefresh = 'r0';
  bool refreshFails = false;
  bool offline = false;
  String Function() accessToken = fakeJwt;
  final validAccess = <String>{};

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw http.ClientException('offline');
    switch (req.url.path) {
      case '/api/auth/login':
        final a = accessToken();
        validAccess.add(a);
        return jsonResponse(
          {'token': a, 'user': userJson},
          headers: {'set-cookie': setCookies(currentRefresh)},
        );
      case '/api/auth/refresh':
        refreshCalls++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (refreshFails ||
            req.headers['Cookie'] != 'refreshToken=$currentRefresh') {
          return http.Response(
            'Refresh token expired or not found for this user',
            401,
          );
        }
        currentRefresh = 'r${++rotation}';
        final a = accessToken();
        validAccess.add(a);
        return jsonResponse(
          {'token': a},
          headers: {'set-cookie': setCookies(currentRefresh)},
        );
      case '/api/user':
      case '/api/convos':
        final auth = req.headers['Authorization']?.replaceFirst('Bearer ', '');
        if (!validAccess.contains(auth)) {
          return jsonResponse({'message': 'Unauthorized'}, status: 401);
        }
        return jsonResponse(
          req.url.path == '/api/user' ? userJson : {'conversations': []},
        );
      case '/api/auth/logout':
        return jsonResponse({'message': 'Logout successful'});
    }
    return http.Response('not found', 404);
  }
}

void main() {
  late FakeServer server;
  late InMemoryTokenStore store;
  late AuthRepository repo;
  final url = Uri.parse('https://chat.example.com');

  setUp(() {
    server = FakeServer();
    store = InMemoryTokenStore();
    repo = AuthRepository(
      store: store,
      httpFactory: (u) =>
          LibreChatHttp(baseUrl: u, client: MockClient(server.handle)),
    );
  });

  Future<void> signIn() =>
      repo.signIn(serverUrl: url, email: 'spike@example.com', password: 'pw');

  test('sign in saves server and refresh token, exposes user', () async {
    await signIn();
    expect(repo.status, AuthStatus.signedIn);
    expect(repo.user!.email, 'spike@example.com');
    expect(store.session!.refreshToken, 'r0');
    expect(store.session!.serverUrl, 'https://chat.example.com');
  });

  test(
    'concurrent refreshes share one request and store the rotated token',
    () async {
      await signIn();
      final tokens = await Future.wait([
        repo.refreshAccessToken(),
        repo.refreshAccessToken(),
        repo.refreshAccessToken(),
      ]);
      expect(server.refreshCalls, 1);
      expect(tokens.toSet().length, 1);
      expect(store.session!.refreshToken, 'r1');

      await repo.refreshAccessToken();
      expect(server.refreshCalls, 2);
      expect(store.session!.refreshToken, 'r2');
    },
  );

  test('access token close to expiry is refreshed before use', () async {
    server.accessToken = () => fakeJwt(expiresIn: const Duration(seconds: 30));
    await signIn();
    server.accessToken = fakeJwt;
    final res = await repo.send('GET', '/api/convos');
    expect(res.statusCode, 200);
    expect(server.refreshCalls, 1);
  });

  test('401 triggers one refresh and a retry', () async {
    await signIn();
    server.validAccess.clear(); // server-side revocation of the access token
    final res = await repo.send('GET', '/api/convos');
    expect(res.statusCode, 200);
    expect(server.refreshCalls, 1);
  });

  test('failed refresh ends the session with a reason', () async {
    await signIn();
    server.refreshFails = true;
    await expectLater(repo.refreshAccessToken(), throwsA(isA<AuthException>()));
    expect(repo.status, AuthStatus.signedOut);
    expect(repo.sessionEndReason!.kind, AuthErrorKind.sessionExpired);
    expect(store.session, isNull);
    expect(await store.readLastServerUrl(), 'https://chat.example.com');
  });

  test('restore refreshes and loads the user', () async {
    store.session = const StoredSession(
      serverUrl: 'https://chat.example.com',
      refreshToken: 'r0',
    );
    await repo.restore();
    expect(repo.status, AuthStatus.signedIn);
    expect(repo.user!.username, 'spike');
    expect(store.session!.refreshToken, 'r1');
  });

  test('restore while offline keeps the saved session', () async {
    store.session = const StoredSession(
      serverUrl: 'https://chat.example.com',
      refreshToken: 'r0',
    );
    server.offline = true;
    await repo.restore();
    expect(repo.status, AuthStatus.unreachable);
    expect(store.session!.refreshToken, 'r0');

    server.offline = false;
    await repo.restore();
    expect(repo.status, AuthStatus.signedIn);
  });

  test('restore with a dead token signs out', () async {
    store.session = const StoredSession(
      serverUrl: 'https://chat.example.com',
      refreshToken: 'stale',
    );
    await repo.restore();
    expect(repo.status, AuthStatus.signedOut);
    expect(store.session, isNull);
  });

  test('sign out clears local state', () async {
    await signIn();
    await repo.signOut();
    expect(repo.status, AuthStatus.signedOut);
    expect(repo.user, isNull);
    expect(store.session, isNull);
    expect(repo.sessionEndReason, isNull);
  });

  test('jwtExpiry reads exp', () {
    final exp = AuthRepository.jwtExpiry(
      fakeJwt(expiresIn: const Duration(minutes: 5)),
    );
    expect(exp!.difference(DateTime.now()).inMinutes, inInclusiveRange(4, 5));
    expect(AuthRepository.jwtExpiry('garbage'), isNull);
  });
}
