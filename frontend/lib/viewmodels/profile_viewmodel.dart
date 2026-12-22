import 'dart:typed_data';

import '../core/constants/news_countries.dart';
import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../data/models/news_explanation.dart';
import '../data/models/user_model.dart';
import '../data/services/profile_service.dart';
import 'base_viewmodel.dart';
import 'news_viewmodel.dart';

/// Allowed profile photos: 2 MB, jpg / png / webp (the avatars bucket enforces the same).
class AvatarRules {
  AvatarRules._();

  static const int maxBytes = 2 * 1024 * 1024;

  /// File type from the first bytes (not the file name). null = not jpg / png / webp.
  static String? extension(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpg';
    if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
    if (b.length >= 12 &&
        String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
      return 'webp';
    }
    return null;
  }
}

/// Profile screen: name, photo, default explanation level and news country.
class ProfileViewModel extends BaseViewModel {
  ProfileViewModel(this._api, this._levels, this._news) {
    // A country picked on the News screen is saved in the profile too.
    _news.onCountryChanged = (code) => _api.saveCountry(code).catchError((_) {});
  }

  final ProfileApi _api;
  final LevelPreference _levels; // same object as the explain screen uses, so it sees the change
  final NewsViewModel _news;

  UserModel? _user;
  ProfileData? _profile;
  bool _uploading = false;

  ProfileData? get profile => _profile;
  bool get uploading => _uploading;

  /// Uploaded photo, else the Google / Facebook photo, else null (the initial is shown).
  String? get photoUrl => _profile?.avatarUrl ?? _user?.photoUrl;

  String get name {
    final n = _profile?.name ?? '';
    return n.isNotEmpty ? n : (_user?.name ?? '');
  }

  /// Called by the provider whenever the logged-in user changes.
  void syncUser(UserModel? user) {
    final changed = user?.id != _user?.id;
    _user = user;
    if (!changed) return;
    _profile = null;
    clearError();
    if (user != null) load();
  }

  Future<void> load() async {
    final user = _user;
    if (user == null) return;
    try {
      var p = await _api.loadProfile();
      if (_user?.id != user.id) return;
      // Google / Facebook users without an own photo: keep the provider photo in the profile,
      // so other users see it next to their comments.
      if (p.avatarUrl == null && user.photoUrl != null) {
        await _api.saveProviderPhoto(user.photoUrl!).catchError((_) {});
      }
      // The profile's country is the default on every device.
      if (p.country != null && p.country != _news.country.code) {
        _news.setCountry(NewsCountries.byCode(p.country));
      }
      _profile = p;
      notifyListeners();
    } catch (e, st) {
      setState(ViewState.error, error: ErrorMapper.handle(e, st));
    }
  }

  /// Returns null on success, else the error to show.
  Future<AppError?> saveName(String name) async {
    final ok = await runSafe(() async {
      await _api.saveName(name);
      return true;
    });
    if (ok != true) return error;
    _profile = (_profile ?? const ProfileData()).copyWith(name: name);
    notifyListeners();
    return null;
  }

  /// Checks and uploads a photo. Returns null on success, else a message to show.
  Future<String?> uploadPhoto(Uint8List bytes) async {
    if (bytes.length > AvatarRules.maxBytes) return 'The photo is too large. The maximum is 2 MB.';
    final ext = AvatarRules.extension(bytes);
    if (ext == null) return 'Please choose a JPG, PNG or WebP image.';
    _uploading = true;
    notifyListeners();
    try {
      final url = await _api.uploadAvatar(bytes, ext);
      _profile = (_profile ?? const ProfileData()).copyWith(avatarUrl: url);
      return null;
    } catch (e, st) {
      return ErrorMapper.handle(e, st).message;
    } finally {
      _uploading = false;
      notifyListeners();
    }
  }

  ExplainLevel get level => _profile?.level ?? ExplainLevel.beginner;

  Future<AppError?> setLevel(ExplainLevel level) async {
    final before = _profile;
    _profile = (_profile ?? const ProfileData()).copyWith(level: level);
    notifyListeners();
    try {
      await _levels.save(level);
      return null;
    } catch (e, st) {
      _profile = before;
      notifyListeners();
      return ErrorMapper.handle(e, st);
    }
  }

  /// Sets the default news country (local setting + profiles.country through the News callback).
  void setCountry(NewsCountry c) {
    _profile = (_profile ?? const ProfileData()).copyWith(country: c.code, clearCountry: c.code == null);
    _news.setCountry(c);
    notifyListeners();
  }
}
