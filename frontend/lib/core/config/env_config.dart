import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Reads values from the bundled `.env` asset.
/// Uses `kIsWeb` (not dart:io Platform) so it compiles for both Web and Android.
class EnvConfig {
  EnvConfig._();

  static Future<void> load() => dotenv.load(fileName: '.env');

  static String get appName => dotenv.env['APP_NAME'] ?? 'Clario';

  static String get environment => dotenv.env['APP_ENV'] ?? 'development';

  static bool get isProduction => environment == 'production';

  static String get apiBaseUrl {
    if (kIsWeb) {
      return dotenv.env['API_BASE_URL_WEB'] ?? 'http://localhost:8000';
    }
    return dotenv.env['API_BASE_URL_ANDROID'] ?? 'http://10.0.2.2:8000';
  }

  // ---- Supabase ----
  static String get supabaseUrl => dotenv.env['SUPABASE_URL']?.trim() ?? '';

  /// The public "anon" / "publishable" key. Never put the service_role key here.
  static String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY']?.trim() ?? '';

  static bool get isSupabaseConfigured => supabaseUrl.startsWith('https://') && supabaseAnonKey.isNotEmpty;

  static Duration get apiTimeout => Duration(
        seconds: int.tryParse(dotenv.env['API_TIMEOUT_SECONDS'] ?? '') ?? 90,
      );
}
