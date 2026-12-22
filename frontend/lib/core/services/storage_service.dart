import 'package:shared_preferences/shared_preferences.dart';

import '../constants/storage_keys.dart';

/// Key-value storage. Backed by SharedPreferences on Android
/// and browser localStorage on Web.
class StorageService {
  StorageService._(this._prefs);

  final SharedPreferences _prefs;

  static Future<StorageService> init() async {
    final prefs = await SharedPreferences.getInstance();
    return StorageService._(prefs);
  }

  String? get token => _prefs.getString(StorageKeys.authToken);

  Future<void> saveToken(String token) => _prefs.setString(StorageKeys.authToken, token);

  Future<void> clearToken() => _prefs.remove(StorageKeys.authToken);

  /// Country chosen on the news screen (null = Worldwide).
  String? get newsCountry => _prefs.getString(StorageKeys.newsCountry);

  Future<void> saveNewsCountry(String? code) =>
      code == null ? _prefs.remove(StorageKeys.newsCountry) : _prefs.setString(StorageKeys.newsCountry, code);
}
