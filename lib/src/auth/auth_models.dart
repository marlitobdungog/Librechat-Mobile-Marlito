/// The signed-in LibreChat user, as returned by `/api/auth/login`.
class LibreChatUser {
  const LibreChatUser({
    required this.id,
    required this.email,
    this.name,
    this.username,
    this.avatar,
    this.role,
  });

  factory LibreChatUser.fromJson(Map<String, dynamic> json) => LibreChatUser(
    id: (json['id'] ?? json['_id'] ?? '').toString(),
    email: (json['email'] ?? '').toString(),
    name: json['name'] as String?,
    username: json['username'] as String?,
    avatar: json['avatar'] as String?,
    role: json['role'] as String?,
  );

  final String id;
  final String email;
  final String? name;
  final String? username;
  final String? avatar;
  final String? role;

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'name': name,
    'username': username,
    'avatar': avatar,
    'role': role,
  };
}

/// What the login screen can offer, from public `GET /api/config`.
class LoginOptions {
  const LoginOptions({
    required this.emailLoginEnabled,
    required this.registrationEnabled,
    required this.socialLoginEnabled,
    this.serverDomain,
    this.appTitle,
  });

  factory LoginOptions.fromJson(Map<String, dynamic> json) => LoginOptions(
    emailLoginEnabled: json['emailLoginEnabled'] != false,
    registrationEnabled: json['registrationEnabled'] == true,
    socialLoginEnabled: json['socialLoginEnabled'] == true,
    serverDomain: json['serverDomain'] as String?,
    appTitle: json['appTitle'] as String?,
  );

  final bool emailLoginEnabled;
  final bool registrationEnabled;
  final bool socialLoginEnabled;
  final String? serverDomain;
  final String? appTitle;
}

sealed class AuthState {
  const AuthState();
}

class SignedOut extends AuthState {
  const SignedOut({this.reason});

  /// Set when the session ended on its own (refresh token expired or
  /// revoked), so the UI can say why the user was sent back to login.
  final String? reason;
}

class SignedIn extends AuthState {
  const SignedIn(this.user);
  final LibreChatUser user;
}

/// Base class for errors the login flow shows to the user.
class AuthException implements Exception {
  const AuthException(this.message, {this.statusCode});

  /// Server-provided message where there is one (e.g. bad credentials,
  /// login rate limit), so the UI can show it as-is.
  final String message;
  final int? statusCode;

  @override
  String toString() => 'AuthException($statusCode): $message';
}

/// The refresh cookie is missing, expired or was rotated away. The user must
/// log in again.
class SessionExpiredException extends AuthException {
  const SessionExpiredException(super.message, {super.statusCode});
}

/// The password was right and the account has 2FA on. Ask for the code and
/// call [AuthClient.verifyTwoFactor] with [tempToken].
class TwoFactorRequiredException extends AuthException {
  const TwoFactorRequiredException(this.tempToken)
    : super('Enter the code from your authenticator app.');
  final String tempToken;
}
