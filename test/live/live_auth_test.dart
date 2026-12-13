// Runs only against a disposable LibreChat instance:
//   LIBRECHAT_URL=http://localhost:3080 LIBRECHAT_EMAIL=... LIBRECHAT_PASSWORD=... \
//     flutter test test/live
// Never point this at a server with real data: it signs in and out repeatedly.
// Use an http:// dev instance (NODE_ENV=development); with NODE_ENV=production
// the refresh cookie is Secure and is only sent over https.
@Tags(['live'])
library;

import 'dart:io';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_client.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/auth/session_store.dart';

void main() {
  final env = Platform.environment;
  final url = env['LIBRECHAT_URL'];
  final email = env['LIBRECHAT_EMAIL'];
  final password = env['LIBRECHAT_PASSWORD'];
  final skip = (url == null || email == null || password == null)
      ? 'Set LIBRECHAT_URL, LIBRECHAT_EMAIL and LIBRECHAT_PASSWORD'
      : null;

  late CookieJar jar;
  late MemorySessionStore store;

  AuthClient client() =>
      AuthClient(baseUrl: Uri.parse(url!), cookieJar: jar, sessionStore: store);

  Future<String?> refreshCookie() async =>
      (await jar.loadForRequest(Uri.parse(url!)))
          .where((c) => c.name == 'refreshToken')
          .map((c) => c.value)
          .firstOrNull;

  setUp(() {
    jar = CookieJar();
    store = MemorySessionStore();
  });

  test('config, login, rotation, shared refresh, agents, logout', () async {
    final c = client();
    final opts = await c.fetchLoginOptions();
    expect(opts.emailLoginEnabled, isTrue);

    final user = await c.login(email!, password!);
    expect(user.email, email);
    final r0 = await refreshCookie();
    expect(r0, isNotNull);

    final tokens = await Future.wait(List.generate(3, (_) => c.refresh()));
    expect(tokens.toSet(), hasLength(1), reason: 'one shared refresh');
    final r1 = await refreshCookie();
    expect(r1, isNot(r0), reason: 'server rotates the refresh cookie');

    // /api/agents rejects non-browser User-Agents with a 200 "Illegal request".
    final agents = await c.api.get<dynamic>('/api/agents');
    expect(agents.statusCode, 200);
    expect(agents.data, isA<Map>());
    expect((agents.data as Map)['object'], 'list');

    final me = await c.api.get<dynamic>('/api/user');
    expect((me.data as Map)['email'], email);

    await c.logout();
    expect(c.state.value, isA<SignedOut>());

    // The cookie we held before logout must now be dead on the server.
    await jar.saveFromResponse(Uri.parse(url!), [Cookie('refreshToken', r1!)]);
    await expectLater(c.refresh(), throwsA(isA<SessionExpiredException>()));
  }, skip: skip);

  test('restore on relaunch refreshes the saved session', () async {
    await client().login(email!, password!);
    final relaunched = client(); // same jar + store, fresh in-memory state
    expect(await relaunched.restore(), isA<SignedIn>());
    expect(relaunched.accessToken, isNotNull);
    final me = await relaunched.api.get<dynamic>('/api/user');
    expect(me.statusCode, 200);
    await relaunched.logout();
  }, skip: skip);

  // bb78404 answers a wrong password with 404 {"message":"Incorrect password."},
  // not 401 as the code-read API map said.
  test('wrong password shows the server message', () async {
    await expectLater(
      client().login(email!, '${password!}-wrong'),
      throwsA(
        isA<AuthException>().having(
          (e) => e.message,
          'message',
          'Incorrect password.',
        ),
      ),
    );
  }, skip: skip);
}
