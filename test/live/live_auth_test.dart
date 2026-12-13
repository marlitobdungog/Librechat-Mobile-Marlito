// Runs only against a disposable LibreChat instance:
//   LIBRECHAT_URL=http://localhost:3080 LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... \
//     flutter test test/live
// Never point this at a server with real data: it signs in and out repeatedly.
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/data/repositories/auth_repository.dart';
import 'package:librechat_mobile/data/services/auth_api.dart';
import 'package:librechat_mobile/data/services/librechat_http.dart';
import 'package:librechat_mobile/data/services/token_store.dart';

void main() {
  final env = Platform.environment;
  final baseUrl = env['LIBRECHAT_URL'];
  final email = env['LIBRECHAT_EMAIL'];
  final password = env['LIBRECHAT_PASSWORD'];
  final skip = (baseUrl == null || email == null || password == null)
      ? 'Set LIBRECHAT_URL, LIBRECHAT_EMAIL and LIBRECHAT_PASSWORD'
      : null;

  late InMemoryTokenStore store;
  late AuthRepository repo;

  setUp(() {
    store = InMemoryTokenStore();
    repo = AuthRepository(store: store);
  });

  tearDown(() => repo.dispose());

  Future<void> signIn() => repo.signIn(
    serverUrl: Uri.parse(baseUrl!),
    email: email!,
    password: password!,
  );

  test('login, rotate, concurrent refresh, agents call, logout', () async {
    await signIn();
    expect(repo.status, AuthStatus.signedIn);
    expect(repo.user!.email, email);
    final r0 = store.session!.refreshToken;

    final tokens = await Future.wait(
      List.generate(3, (_) => repo.refreshAccessToken()),
    );
    expect(tokens.toSet().length, 1, reason: 'one shared refresh');
    final r1 = store.session!.refreshToken;
    expect(r1, isNot(r0), reason: 'server rotates the refresh token');

    // /api/agents rejects non-browser User-Agents; ours must pass.
    final agents = await repo.send('GET', '/api/agents');
    expect(agents.statusCode, 200);
    expect(agents.body, isNot(contains('Illegal request')));
    expect(agents.body, contains('"object":"list"'));

    final me = await repo.send('GET', '/api/user');
    expect(me.statusCode, 200);

    await repo.signOut();
    expect(store.session, isNull);

    // After logout the last refresh token must be dead.
    final api = AuthApi(LibreChatHttp(baseUrl: Uri.parse(baseUrl!)));
    await expectLater(
      api.refresh(r1),
      throwsA(
        isA<AuthException>().having(
          (e) => e.kind,
          'kind',
          AuthErrorKind.sessionExpired,
        ),
      ),
    );
  }, skip: skip);

  test('restore from a saved refresh token', () async {
    await signIn();
    final saved = store.session!;
    final fresh = AuthRepository(store: InMemoryTokenStore()..session = saved);
    await fresh.restore();
    expect(fresh.status, AuthStatus.signedIn);
    expect(fresh.user!.email, email);
    fresh.dispose();
  }, skip: skip);

  test('wrong password is reported as invalid credentials', () async {
    await expectLater(
      repo.signIn(
        serverUrl: Uri.parse(baseUrl!),
        email: email!,
        password: 'definitely-wrong-password',
      ),
      throwsA(
        isA<AuthException>().having(
          (e) => e.kind,
          'kind',
          AuthErrorKind.invalidCredentials,
        ),
      ),
    );
  }, skip: skip);
}
