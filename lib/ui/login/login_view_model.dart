import 'package:flutter/foundation.dart';

import '../../data/repositories/auth_repository.dart';
import '../../data/services/auth_api.dart';

/// Parses what the user typed into a server base URL.
///
/// Adds `https://` when no scheme is given and drops trailing slashes.
/// Plain `http://` is refused unless [allowHttp] (debug builds), since the
/// app sends passwords and tokens.
Uri? parseServerUrl(String input, {bool allowHttp = kDebugMode}) {
  var text = input.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && !(allowHttp && uri.scheme == 'http')) {
    return null;
  }
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: path,
  );
}

String messageForAuthError(AuthException e) => switch (e.kind) {
  AuthErrorKind.invalidCredentials => 'Email or password is incorrect.',
  AuthErrorKind.twoFactorRequired =>
    'This account uses two-factor sign-in, which the app does not support yet.',
  AuthErrorKind.sessionExpired => 'Your session expired. Please sign in again.',
  AuthErrorKind.rateLimited =>
    'Too many attempts. Wait a minute and try again.',
  AuthErrorKind.rejected =>
    'The server refused this app${e.message == null ? '' : ': ${e.message}'}.',
  AuthErrorKind.network => "Couldn't reach a LibreChat server at that address.",
  AuthErrorKind.server =>
    'The server returned an error${e.message == null ? '' : ': ${e.message}'}.',
};

class LoginViewModel extends ChangeNotifier {
  LoginViewModel(this._auth);

  final AuthRepository _auth;

  bool _busy = false;
  String? _error;

  bool get busy => _busy;
  String? get error => _error;

  Future<String?> initialServerUrl() => _auth.lastServerUrl();

  /// Returns true on success.
  Future<bool> submit({
    required String server,
    required String email,
    required String password,
  }) async {
    if (_busy) return false;
    final url = parseServerUrl(server);
    if (url == null) {
      _setError('Enter your server address, for example chat.example.com.');
      return false;
    }
    if (email.trim().isEmpty || password.isEmpty) {
      _setError('Enter your email and password.');
      return false;
    }
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await _auth.signIn(serverUrl: url, email: email, password: password);
      return true;
    } on AuthException catch (e) {
      _error = messageForAuthError(e);
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void _setError(String message) {
    _error = message;
    notifyListeners();
  }
}
