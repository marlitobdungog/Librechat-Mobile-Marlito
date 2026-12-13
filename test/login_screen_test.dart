import 'package:flutter_test/flutter_test.dart';
import 'package:librechat_mobile/src/auth/auth_models.dart';
import 'package:librechat_mobile/src/ui/login_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('validates, submits and shows server errors', (tester) async {
    Uri? gotServer;
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          onLogin: (server, email, password) async {
            gotServer = server;
            throw const AuthException('Email or password is incorrect.');
          },
          onVerifyTwoFactor: (_, _, _) async {},
        ),
      ),
    );

    await tester.tap(find.text('Sign in').last);
    await tester.pump();
    expect(find.text('Enter your server address.'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'chat.example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'me@example.com');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(gotServer.toString(), 'https://chat.example.com');
    expect(find.text('Email or password is incorrect.'), findsOneWidget);
  });

  testWidgets('2FA: asks for the code, then verifies it', (tester) async {
    String? gotToken, gotCode;
    var backup = false;
    await tester.pumpWidget(
      MaterialApp(
        home: LoginScreen(
          onLogin: (_, _, _) async =>
              throw const TwoFactorRequiredException('temp-1'),
          onVerifyTwoFactor: (t, code, isBackup) async {
            gotToken = t;
            gotCode = code;
            backup = isBackup;
            throw const AuthException('Invalid 2FA code or backup code');
          },
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'chat.example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'me@example.com');
    await tester.enterText(find.byType(TextFormField).at(2), 'pw');
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();

    expect(find.text('Two-step verification'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('code')), '123456');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(gotToken, 'temp-1');
    expect(gotCode, '123456');
    expect(backup, isFalse);
    expect(find.text('Invalid 2FA code or backup code'), findsOneWidget);

    await tester.tap(find.text('Use a backup code'));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('code')), 'abc-def');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();
    expect(backup, isTrue);

    await tester.tap(find.text('Back'));
    await tester.pump();
    expect(find.text('Sign in'), findsWidgets);
  });
}
