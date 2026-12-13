// 2FA sign-in against a disposable LibreChat instance whose test user has
// 2FA turned on:
//   LIBRECHAT_URL=... LIBRECHAT_2FA_EMAIL=... LIBRECHAT_2FA_PASSWORD=... \
//   LIBRECHAT_2FA_SECRET=<base32 TOTP secret> [LIBRECHAT_2FA_BACKUP=<code>] \
//   flutter test test/live/live_two_factor_test.dart
// The backup code is used up by the test.
@Tags(['live'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_client.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/auth/session_store.dart';

/// RFC 6238 TOTP (SHA-1, 6 digits, 30 s), as authenticator apps use.
String totp(String base32Secret, {DateTime? at}) {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final clean = base32Secret.toUpperCase().replaceAll(RegExp('[^A-Z2-7]'), '');
  final bytes = <int>[];
  var buffer = 0, bits = 0;
  for (final ch in clean.split('')) {
    buffer = (buffer << 5) | alphabet.indexOf(ch);
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      bytes.add((buffer >> bits) & 0xff);
    }
  }
  final counter = (at ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000 ~/ 30;
  final msg = ByteData(8)..setInt64(0, counter);
  final h = Hmac(sha1, bytes).convert(msg.buffer.asUint8List()).bytes;
  final o = h.last & 0xf;
  final v =
      ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return (v % 1000000).toString().padLeft(6, '0');
}

void main() {
  final env = Platform.environment;
  final url = env['LIBRECHAT_URL'];
  final email = env['LIBRECHAT_2FA_EMAIL'];
  final password = env['LIBRECHAT_2FA_PASSWORD'];
  final secret = env['LIBRECHAT_2FA_SECRET'];
  final backup = env['LIBRECHAT_2FA_BACKUP'];
  final skip = [url, email, password, secret].contains(null)
      ? 'Set LIBRECHAT_URL, LIBRECHAT_2FA_EMAIL, LIBRECHAT_2FA_PASSWORD, LIBRECHAT_2FA_SECRET'
      : null;

  AuthClient client() => AuthClient(
    baseUrl: Uri.parse(url!),
    cookieJar: CookieJar(),
    sessionStore: MemorySessionStore(),
  );

  Future<String> tempToken(AuthClient c) async {
    try {
      await c.login(email!, password!);
    } on TwoFactorRequiredException catch (e) {
      return e.tempToken;
    }
    fail('expected the server to ask for a 2FA code');
  }

  test('TOTP matches the RFC 6238 test vector', () {
    // RFC 6238 appendix B, SHA-1, T=59 -> 94287082 (last 6 digits 287082).
    expect(
      totp(
        'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
        at: DateTime.utc(1970, 1, 1, 0, 0, 59),
      ),
      '287082',
    );
  });

  test('wrong code is refused with the server message', () async {
    final c = client();
    final t = await tempToken(c);
    await expectLater(
      c.verifyTwoFactor(t, '000000'),
      throwsA(isA<AuthException>()),
    );
    expect(c.state.value, isA<SignedOut>());
  }, skip: skip);

  test('authenticator code signs in; refresh cookie works', () async {
    final c = client();
    final t = await tempToken(c);
    final user = await c.verifyTwoFactor(t, totp(secret!));
    expect(user.email, email);
    await c.refresh();
    final me = await c.api.get<dynamic>('/api/user');
    expect(me.statusCode, 200);
    await c.logout();
  }, skip: skip);

  test('backup code signs in', () async {
    final c = client();
    final t = await tempToken(c);
    await c.verifyTwoFactor(t, backup!, isBackupCode: true);
    expect(c.state.value, isA<SignedIn>());
    await c.logout();
  }, skip: skip ?? (backup == null ? 'Set LIBRECHAT_2FA_BACKUP' : null));
}
