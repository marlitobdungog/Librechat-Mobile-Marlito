import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/api/server_url.dart';

void main() {
  test('adds https and strips trailing slash and query', () {
    expect(
      normalizeServerUrl(' chat.example.com/ ').toString(),
      'https://chat.example.com',
    );
    expect(
      normalizeServerUrl('https://x.io:8443/lc/?a=1#f').toString(),
      'https://x.io:8443/lc',
    );
  });

  test('rejects http unless allowed', () {
    expect(
      () => normalizeServerUrl('http://x.io'),
      throwsA(isA<InvalidServerUrl>()),
    );
    expect(
      normalizeServerUrl('http://10.0.2.2:3080', allowHttp: true).toString(),
      'http://10.0.2.2:3080',
    );
  });

  test('rejects empty', () {
    expect(() => normalizeServerUrl('  '), throwsA(isA<InvalidServerUrl>()));
  });
}
