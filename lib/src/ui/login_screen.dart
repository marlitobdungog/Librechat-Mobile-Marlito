import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api/server_url.dart';
import '../auth/auth_models.dart';

typedef LoginCallback = Future<void> Function(
  Uri server,
  String email,
  String password,
);

typedef TwoFactorCallback = Future<void> Function(
  String tempToken,
  String code,
  bool isBackupCode,
);

/// Email + password sign-in, then a 2FA code step if the account has 2FA.
/// Social and passkey login are not supported.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.onLogin,
    required this.onVerifyTwoFactor,
    this.initialServer,
    this.notice,
  });

  final LoginCallback onLogin;
  final TwoFactorCallback onVerifyTwoFactor;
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
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Set once the password is accepted and the server wants a 2FA code.
  String? _tempToken;
  bool _useBackupCode = false;

  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    _code.dispose();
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
    } on TwoFactorRequiredException catch (e) {
      setState(() {
        _tempToken = e.tempToken;
        _code.clear();
        _useBackupCode = false;
      });
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitCode() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(
        () => _error = _useBackupCode
            ? 'Enter a backup code.'
            : 'Enter the 6-digit code.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onVerifyTwoFactor(_tempToken!, code, _useBackupCode);
    } on AuthException catch (e) {
      // An expired challenge means starting over with the password.
      final expired = e.message.toLowerCase().contains('temporary token');
      setState(() {
        _error = expired ? 'That took too long. Sign in again.' : e.message;
        if (expired) _tempToken = null;
      });
    } catch (_) {
      setState(() => _error = 'Could not reach the server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _codeStep(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Two-step verification', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          _useBackupCode
              ? 'Enter one of your backup codes.'
              : 'Enter the 6-digit code from your authenticator app.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 16),
        ],
        TextField(
          key: const ValueKey('code'),
          controller: _code,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _useBackupCode ? 'Backup code' : 'Code',
          ),
          keyboardType: _useBackupCode
              ? TextInputType.text
              : TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          autocorrect: false,
          onSubmitted: (_) => _submitCode(),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _submitCode,
          child: _busy
              ? const SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Verify'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _useBackupCode = !_useBackupCode;
                  _code.clear();
                  _error = null;
                }),
          child: Text(
            _useBackupCode ? 'Use authenticator code' : 'Use a backup code',
          ),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => setState(() {
                  _tempToken = null;
                  _error = null;
                }),
          child: const Text('Back'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_tempToken != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: _codeStep(theme),
              ),
            ),
          ),
        ),
      );
    }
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
                      Center(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/icon/icon.png',
                            width: 72,
                            height: 72,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Orbit',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Sign in to your LibreChat server.',
                        textAlign: TextAlign.center,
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
