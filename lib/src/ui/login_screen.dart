import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/server_url.dart';
import '../auth/auth_models.dart';

typedef LoginCallback = Future<void> Function(
  Uri server,
  String email,
  String password,
);

/// Email + password sign-in. Social, passkey and 2FA are out of scope for v1.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.onLogin,
    this.initialServer,
    this.notice,
  });

  final LoginCallback onLogin;
  final String? initialServer;

  /// Shown above the form, e.g. "Your session has expired."
  final String? notice;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  late final _server = TextEditingController(text: widget.initialServer);
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Uri? _parseServer() {
    try {
      return normalizeServerUrl(_server.text, allowHttp: kDebugMode);
    } on InvalidServerUrl {
      return null;
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onLogin(_parseServer()!, _email.text, _password.text);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final notice = _error ?? widget.notice;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Sign in', style: theme.textTheme.headlineMedium),
                      const SizedBox(height: 8),
                      Text(
                        'Connect to your LibreChat server.',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 24),
                      if (notice != null) ...[
                        Text(
                          notice,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                        const SizedBox(height: 16),
                      ],
                      TextFormField(
                        controller: _server,
                        decoration: const InputDecoration(
                          labelText: 'Server',
                          hintText: 'chat.example.com',
                        ),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        validator: (v) {
                          try {
                            normalizeServerUrl(v ?? '', allowHttp: kDebugMode);
                            return null;
                          } on InvalidServerUrl catch (e) {
                            return e.message;
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Email'),
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        autocorrect: false,
                        validator: (v) => (v == null || !v.contains('@'))
                            ? 'Enter your email.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        validator: (v) => (v == null || v.isEmpty)
                            ? 'Enter your password.'
                            : null,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
