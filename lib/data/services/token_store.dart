import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// What survives an app restart: the server and the rotating refresh token.
///
/// The short-lived access token is kept in memory only.
class StoredSession {
  const StoredSession({required this.serverUrl, required this.refreshToken});

  final String serverUrl;
  final String refreshToken;
}

abstract class TokenStore {
  Future<StoredSession?> read();
  Future<void> write(StoredSession session);
  Future<void> clear();

  /// Last server URL used, kept after sign-out so the login form can prefill it.
  Future<String?> readLastServerUrl();
}

/// Keychain (iOS) / EncryptedSharedPreferences-backed Keystore (Android).
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static const _kServer = 'server_url';
  static const _kRefresh = 'refresh_token';

  @override
  Future<StoredSession?> read() async {
    final server = await _storage.read(key: _kServer);
    final refresh = await _storage.read(key: _kRefresh);
    if (server == null || refresh == null) return null;
    return StoredSession(serverUrl: server, refreshToken: refresh);
  }

  @override
  Future<void> write(StoredSession session) async {
    await _storage.write(key: _kServer, value: session.serverUrl);
    await _storage.write(key: _kRefresh, value: session.refreshToken);
  }

  @override
  Future<void> clear() => _storage.delete(key: _kRefresh);

  @override
  Future<String?> readLastServerUrl() => _storage.read(key: _kServer);
}

/// For tests and previews.
class InMemoryTokenStore implements TokenStore {
  StoredSession? session;
  String? lastServerUrl;

  @override
  Future<StoredSession?> read() async => session;

  @override
  Future<void> write(StoredSession s) async {
    session = s;
    lastServerUrl = s.serverUrl;
  }

  @override
  Future<void> clear() async => session = null;

  @override
  Future<String?> readLastServerUrl() async => lastServerUrl;
}
