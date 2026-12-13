import 'package:cookie_jar/cookie_jar.dart';
import 'package:material_ui/material_ui.dart';

import 'src/api/secure_cookie_storage.dart';
import 'src/auth/auth_client.dart';
import 'src/auth/auth_models.dart';
import 'src/auth/session_store.dart';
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

  Future<void> _login(Uri server, String email, String password) async {
    var client = _client;
    if (client == null || client.baseUrl != server) {
      client = AuthClient(
        baseUrl: server,
        cookieJar: widget.cookieJar,
        sessionStore: widget.sessionStore,
      );
    }
    await client.login(email, password);
    setState(() => _client = client);
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0F766E); // teal, matches the v1 mockups
    return MaterialApp(
      title: 'LibreChat',
      theme: ThemeData(colorScheme: .fromSeed(seedColor: seed)),
      darkTheme: ThemeData(
        colorScheme: .fromSeed(seedColor: seed, brightness: .dark),
      ),
      home: _client == null
          ? LoginScreen(onLogin: _login)
          : ValueListenableBuilder<AuthState>(
              valueListenable: _client!.state,
              builder: (context, state, _) => switch (state) {
                SignedIn(:final user) => _SignedInPlaceholder(
                  user: user,
                  onLogout: _client!.logout,
                ),
                SignedOut(:final reason) => LoginScreen(
                  onLogin: _login,
                  initialServer: _client!.baseUrl.toString(),
                  notice: reason,
                ),
              },
            ),
    );
  }
}

/// Stand-in until the chat list lands.
class _SignedInPlaceholder extends StatelessWidget {
  const _SignedInPlaceholder({required this.user, required this.onLogout});
  final LibreChatUser user;
  final Future<void> Function() onLogout;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('LibreChat'),
      actions: [
        IconButton(
          tooltip: 'Sign out',
          icon: const Icon(Icons.logout),
          onPressed: onLogout,
        ),
      ],
    ),
    body: Center(child: Text('Signed in as ${user.name ?? user.email}')),
  );
}
