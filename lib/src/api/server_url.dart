class InvalidServerUrl implements Exception {
  const InvalidServerUrl(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Turns what the user typed ("chat.example.com", "https://x/ ") into a
/// base URL. HTTPS is required: the refresh cookie is `Secure` outside dev
/// mode, and Android blocks cleartext by default. [allowHttp] exists for
/// testing against a throwaway local instance in debug builds.
Uri normalizeServerUrl(String input, {bool allowHttp = false}) {
  var text = input.trim();
  if (text.isEmpty) throw const InvalidServerUrl('Enter your server address.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) {
    throw const InvalidServerUrl('That does not look like a server address.');
  }
  if (uri.scheme != 'https' && !(allowHttp && uri.scheme == 'http')) {
    throw const InvalidServerUrl('The server must use HTTPS.');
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
