import 'package:cookie_jar/cookie_jar.dart';
import 'package:material_ui/material_ui.dart';

import 'src/api/secure_cookie_storage.dart';
import 'src/auth/auth_client.dart';
import 'src/auth/auth_models.dart';
import 'src/auth/session_store.dart';
import 'src/chat/chat_api.dart';
import 'src/ui/home.dart';
import 'src/ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cookieJar = PersistCookieJar(storage: SecureCookieStorage());
  final sessionStore = SecureSessionStore();
  final saved = await sessionStore.read();
  AuthClient? client;
  if (saved != null) {
    client = AuthClient(
      baseUrl: saved.serverUrl,
      cookieJar: cookieJar,
      sessionStore: sessionStore,
    );
    await client.restore();
  }
  runApp(
    LibreChatApp(
      cookieJar: cookieJar,
      sessionStore: sessionStore,
      initialClient: client,
    ),
  );
}

class LibreChatApp extends StatefulWidget {
  const LibreChatApp({
    super.key,
    required this.cookieJar,
    required this.sessionStore,
    this.initialClient,
  });

  final CookieJar cookieJar;
  final SessionStore sessionStore;
  final AuthClient? initialClient;

  @override
  State<LibreChatApp> createState() => _LibreChatAppState();
}

class _LibreChatAppState extends State<LibreChatApp> {
  late AuthClient? _client = widget.initialClient;
  final _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _client?.state.addListener(_onAuthChange);
  }

  /// When the session ends (sign-out or expired refresh cookie), drop any
  /// chat screens so the login screen is what shows.
  void _onAuthChange() {
    if (_client?.state.value is SignedOut) {
      _navigator.currentState?.popUntil((r) => r.isFirst);
    }
  }

  /// The client a sign-in is in progress on (between password and 2FA code).
  AuthClient? _signingIn;

  Future<void> _login(Uri server, String email, String password) async {
    var client = _client;
    if (client == null || client.baseUrl != server) {
      client = AuthClient(
        baseUrl: server,
        cookieJar: widget.cookieJar,
        sessionStore: widget.sessionStore,
      );
    }
    _signingIn = client;
    await client.login(email, password); // may throw TwoFactorRequired
    _adopt(client);
  }

  Future<void> _verifyTwoFactor(
    String tempToken,
    String code,
    bool isBackupCode,
  ) async {
    final client = _signingIn!;
    await client.verifyTwoFactor(tempToken, code, isBackupCode: isBackupCode);
    _adopt(client);
  }

  void _adopt(AuthClient client) {
    _signingIn = null;
    if (!identical(client, _client)) {
      _client?.state.removeListener(_onAuthChange);
      client.state.addListener(_onAuthChange);
    }
    setState(() => _client = client);
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0F766E); // teal, matches the v1 mockups
    return MaterialApp(
      navigatorKey: _navigator,
      title: 'LibreChat',
      theme: ThemeData(colorScheme: .fromSeed(seedColor: seed)),
      darkTheme: ThemeData(
        colorScheme: .fromSeed(seedColor: seed, brightness: .dark),
      ),
      home: _client == null
          ? LoginScreen(onLogin: _login, onVerifyTwoFactor: _verifyTwoFactor)
          : ValueListenableBuilder<AuthState>(
              valueListenable: _client!.state,
              builder: (context, state, _) => switch (state) {
                SignedIn(:final user) => Home(
                  key: ValueKey(_client),
                  api: ChatApi(_client!.api),
                  user: user,
                  onSignOut: _client!.logout,
                ),
                SignedOut(:final reason) => LoginScreen(
                  onLogin: _login,
                  onVerifyTwoFactor: _verifyTwoFactor,
                  initialServer: _client!.baseUrl.toString(),
                  notice: reason,
                ),
              },
            ),
    );
  }
}
