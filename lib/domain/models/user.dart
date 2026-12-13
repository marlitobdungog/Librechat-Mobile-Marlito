/// The signed-in LibreChat user (subset of `GET /api/user`).
class User {
  const User({
    required this.id,
    required this.name,
    required this.username,
    required this.email,
    this.avatar,
    this.role,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: (json['id'] ?? json['_id']) as String,
    name: (json['name'] as String?) ?? '',
    username: (json['username'] as String?) ?? '',
    email: (json['email'] as String?) ?? '',
    avatar: json['avatar'] as String?,
    role: json['role'] as String?,
  );

  final String id;
  final String name;
  final String username;
  final String email;
  final String? avatar;
  final String? role;

  String get displayName =>
      name.isNotEmpty ? name : (username.isNotEmpty ? username : email);
}
