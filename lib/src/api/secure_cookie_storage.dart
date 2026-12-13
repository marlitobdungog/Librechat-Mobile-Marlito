import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A [Storage] for [PersistCookieJar] that keeps cookies in the platform
/// keystore (Keychain / Android Keystore-backed storage) instead of plain
/// files. The refresh token cookie is a 7-day credential, so it must not sit
/// on disk unencrypted.
class SecureCookieStorage implements Storage {
  SecureCookieStorage({FlutterSecureStorage? storage, this.prefix = 'cookies.'})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  final String prefix;

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) => _storage.read(key: '$prefix$key');

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: '$prefix$key', value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: '$prefix$key');

  @override
  Future<void> deleteAll(List<String> keys) async {
    for (final key in keys) {
      await delete(key);
    }
  }
}
