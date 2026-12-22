import 'package:supabase_flutter/supabase_flutter.dart' show User;

class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    this.photoUrl,
  });

  /// Google / Facebook profile photo (null for email accounts).
  final String? photoUrl;

  UserModel copyWith({String? name}) => UserModel(id: id, name: name ?? this.name, email: email, photoUrl: photoUrl);

  final String id;
  final String name;
  final String email;

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: (json['id'] ?? json['_id'] ?? '').toString(),
        name: json['name'] as String? ?? '',
        email: json['email'] as String? ?? '',
      );

  /// Builds a user from Supabase Auth. `name` is saved in the user's
  /// metadata at sign-up.
  factory UserModel.fromSupabase(User user) {
    final meta = user.userMetadata ?? const {};
    return UserModel(
      id: user.id,
      // Email sign-up stores `name`; Google provides `name` / `full_name`.
      name: (meta['name'] ?? meta['full_name']) as String? ?? '',
      email: user.email ?? '',
      photoUrl: _photo(meta['avatar_url']) ?? _photo(meta['picture']),
    );
  }

  static String? _photo(Object? v) => v is String && v.startsWith('https://') ? v : null;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'email': email};
}
