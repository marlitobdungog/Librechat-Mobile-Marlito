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
}
