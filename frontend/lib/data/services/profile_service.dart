import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions, SupabaseClient, UserAttributes;

import '../models/news_explanation.dart';

/// The logged-in user's own profile row (public.profiles).
class ProfileData {
  const ProfileData({this.name = '', this.avatarUrl, this.level = ExplainLevel.beginner, this.country});

  final String name;

  /// Public URL of the photo: an uploaded one (avatars bucket) or the Google / Facebook photo.
  final String? avatarUrl;
  final ExplainLevel level;

  /// 2-letter news country, null = Worldwide.
  final String? country;

  ProfileData copyWith(
          {String? name, String? avatarUrl, ExplainLevel? level, String? country, bool clearCountry = false}) =>
      ProfileData(
        name: name ?? this.name,
        avatarUrl: avatarUrl ?? this.avatarUrl,
        level: level ?? this.level,
        country: clearCountry ? null : (country ?? this.country),
      );
}

/// Profile reads / writes used by the Profile screen. An interface, so widget tests can use a fake.
abstract class ProfileApi {
  Future<ProfileData> loadProfile();
  Future<void> saveName(String name);

  /// Uploads [bytes] as avatars/<uid>/avatar.<ext>, removes the old photo, saves the URL. Returns the URL.
  Future<String> uploadAvatar(Uint8List bytes, String ext);

  /// Saves the Google / Facebook photo URL when the user has no photo yet (so commenters see it).
  Future<void> saveProviderPhoto(String url);
  Future<void> saveCountry(String? code);
}

/// The explanation level the user chose last (profiles.preferred_level).
/// An interface, so widget tests can use a fake.
abstract class LevelPreference {
  /// The saved level; beginner when unknown (not logged in, no row, error).
  Future<ExplainLevel> load();

  /// Remembers [level] (shown at once for the next article, saved to the profile).
  Future<void> save(ExplainLevel level);
}

/// Reads / writes `profiles.preferred_level` of the logged-in user (RLS: own row only;
/// the column is in the user's UPDATE grant). Kept in memory, so opening an article
/// does not wait for the database every time.
class ProfileService implements LevelPreference, ProfileApi {
  ProfileService(this._client);

  final SupabaseClient _client;
  String? _userId;
  ExplainLevel? _level;

  @override
  Future<ExplainLevel> load() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return ExplainLevel.beginner;
    if (uid == _userId && _level != null) return _level!;
    final row = await _client.from('profiles').select('preferred_level').eq('id', uid).maybeSingle();
    _userId = uid;
    _level = ExplainLevel.fromApi(row?['preferred_level']);
    return _level!;
  }

  @override
  Future<void> save(ExplainLevel level) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    _userId = uid;
    _level = level;
    await _client.from('profiles').update({'preferred_level': level.apiValue}).eq('id', uid);
  }

  String _uid() {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw StateError('not logged in');
    return uid;
  }

  @override
  Future<ProfileData> loadProfile() async {
    final uid = _uid();
    final row =
        await _client.from('profiles').select('name, avatar_url, preferred_level, country').eq('id', uid).maybeSingle();
    final level = ExplainLevel.fromApi(row?['preferred_level']);
    _userId = uid;
    _level = level;
    return ProfileData(
      name: (row?['name'] as String?) ?? '',
      avatarUrl: row?['avatar_url'] as String?,
      level: level,
      country: row?['country'] as String?,
    );
  }

  @override
  Future<void> saveName(String name) async {
    final uid = _uid();
    await _client.from('profiles').update({'name': name}).eq('id', uid);
    // Also in the auth metadata, which the app uses for the name shown elsewhere.
    await _client.auth.updateUser(UserAttributes(data: {'name': name}));
  }

  @override
  Future<String> uploadAvatar(Uint8List bytes, String ext) async {
    final uid = _uid();
    final storage = _client.storage.from('avatars');
    final path = '$uid/avatar.$ext';
    await storage.uploadBinary(path, bytes,
        fileOptions: FileOptions(upsert: true, contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext'));
    // Remove an older photo with another extension (avatar.png -> avatar.jpg).
    final old = (await storage.list(path: uid)).map((f) => '$uid/${f.name}').where((p) => p != path).toList();
    if (old.isNotEmpty) await storage.remove(old);
    // ?v= so browsers / the CDN show the new photo at once (same path as before).
    final url = '${storage.getPublicUrl(path)}?v=${DateTime.now().millisecondsSinceEpoch}';
    await _client.from('profiles').update({'avatar_url': url}).eq('id', uid);
    return url;
  }

  @override
  Future<void> saveProviderPhoto(String url) async {
    if (!url.startsWith('https://') || url.length > 500) return;
    await _client.from('profiles').update({'avatar_url': url}).eq('id', _uid()).isFilter('avatar_url', null);
  }

  @override
  Future<void> saveCountry(String? code) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client.from('profiles').update({'country': code}).eq('id', uid);
  }
}
