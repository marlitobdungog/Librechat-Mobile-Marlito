import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'auth_models.dart';

/// What we keep between app launches, besides the cookie jar.
/// The access token is never persisted: it lives 15 minutes and is cheap to
/// get again with the refresh cookie.
class StoredSession {
  const StoredSession({required this.serverUrl, required this.user});

  final Uri serverUrl;
  final LibreChatUser user;

  Map<String, dynamic> toJson() => {
    'serverUrl': serverUrl.toString(),
    'user': user.toJson(),
  };

  factory StoredSession.fromJson(Map<String, dynamic> json) => StoredSession(
    serverUrl: Uri.parse(json['serverUrl'] as String),
    user: LibreChatUser.fromJson((json['user'] as Map).cast<String, dynamic>()),
  );
}

abstract class SessionStore {
  Future<StoredSession?> read();
  Future<void> write(StoredSession session);
  Future<void> clear();
}

class SecureSessionStore implements SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'session.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<StoredSession?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      return StoredSession.fromJson(
        (jsonDecode(raw) as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      await clear();
      return null;
    }
  }

  @override
  Future<void> write(StoredSession session) =>
      _storage.write(key: _key, value: jsonEncode(session.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}

class MemorySessionStore implements SessionStore {
  StoredSession? session;

  @override
  Future<StoredSession?> read() async => session;

  @override
  Future<void> write(StoredSession session) async => this.session = session;

  @override
  Future<void> clear() async => session = null;
}
