import 'package:material_ui/material_ui.dart';

import 'data/repositories/auth_repository.dart';
import 'ui/home/home_screen.dart';
import 'ui/login/login_screen.dart';
import 'ui/login/login_view_model.dart';

const _teal = Color(0xFF0F766E);

class LibreChatApp extends StatefulWidget {
  const LibreChatApp({super.key, required this.auth});

  final AuthRepository auth;

  @override
  State<LibreChatApp> createState() => _LibreChatAppState();
}

class _LibreChatAppState extends State<LibreChatApp> {
  late final LoginViewModel _loginVm = LoginViewModel(widget.auth);

  @override
  void dispose() {
    _loginVm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LibreChat',
      theme: ThemeData(colorSchemeSeed: _teal),
      darkTheme: ThemeData(colorSchemeSeed: _teal, brightness: Brightness.dark),
      home: ListenableBuilder(
        listenable: widget.auth,
        builder: (context, _) {
          final auth = widget.auth;
          switch (auth.status) {
            case AuthStatus.restoring:
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            case AuthStatus.unreachable:
              return _Unreachable(auth: auth);
            case AuthStatus.signedIn:
              return HomeScreen(auth: auth);
            case AuthStatus.signedOut:
              final reason = auth.sessionEndReason;
              return LoginScreen(
                viewModel: _loginVm,
                notice: reason == null ? null : messageForAuthError(reason),
              );
          }
        },
      ),
    );
  }
}

class _Unreachable extends StatelessWidget {
  const _Unreachable({required this.auth});

  final AuthRepository auth;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(
                "Can't reach ${auth.serverUrl?.host ?? 'your server'}.",
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: auth.restore, child: const Text('Retry')),
              TextButton(
                onPressed: auth.signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
