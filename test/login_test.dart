import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:librechat_mobile/app.dart';
import 'package:librechat_mobile/data/repositories/auth_repository.dart';
import 'package:librechat_mobile/data/services/librechat_http.dart';
import 'package:librechat_mobile/data/services/token_store.dart';
import 'package:librechat_mobile/ui/login/login_view_model.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  group('parseServerUrl', () {
    test('adds https and trims slashes', () {
      expect(
        parseServerUrl(' chat.example.com/ ', allowHttp: false).toString(),
        'https://chat.example.com',
      );
      expect(
        parseServerUrl('https://x.io:8443/lc//', allowHttp: false).toString(),
        'https://x.io:8443/lc',
      );
    });

    test('refuses http unless allowed, and junk', () {
      expect(parseServerUrl('http://10.0.0.5:3080', allowHttp: false), isNull);
      expect(
        parseServerUrl('http://10.0.0.5:3080', allowHttp: true).toString(),
        'http://10.0.0.5:3080',
      );
      expect(parseServerUrl('', allowHttp: true), isNull);
      expect(parseServerUrl('ftp://x.io', allowHttp: true), isNull);
    });
  });

  testWidgets(
    'wrong password shows an error, right one opens home, sign out returns',
    (tester) async {
      final store = InMemoryTokenStore();
      final auth = AuthRepository(
        store: store,
        httpFactory: (u) => LibreChatHttp(
          baseUrl: u,
          client: MockClient((req) async {
            if (req.url.path == '/api/auth/login') {
              if (req.body.contains('"password":"good"')) {
                return jsonResponse(
                  {'token': fakeJwt(), 'user': userJson},
                  headers: {'set-cookie': setCookies('r0')},
                );
              }
              return jsonResponse({
                'message': 'Incorrect password.',
              }, status: 401);
            }
            return jsonResponse({});
          }),
        ),
      );
      await auth.restore();
      await tester.pumpWidget(LibreChatApp(auth: auth));
      await tester.pumpAndSettle();

      expect(find.text('Sign in to LibreChat'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('server')),
        'chat.example.com',
      );
      await tester.enterText(
        find.byKey(const Key('email')),
        'spike@example.com',
      );
      await tester.enterText(find.byKey(const Key('password')), 'bad');
      await tester.tap(find.byKey(const Key('submit')));
      await tester.pumpAndSettle();
      expect(find.text('Email or password is incorrect.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('password')), 'good');
      await tester.tap(find.byKey(const Key('submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Signed in as Spike'), findsOneWidget);

      await tester.tap(find.byKey(const Key('signOut')));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to LibreChat'), findsOneWidget);
    },
  );
}
