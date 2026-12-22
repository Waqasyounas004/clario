import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/env_config.dart';
import 'core/network/api_client.dart';
import 'core/services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await EnvConfig.load();

  if (!EnvConfig.isSupabaseConfigured) {
    runApp(const _ConfigErrorApp());
    return;
  }

  // Restores any saved session before the first screen is shown.
  await Supabase.initialize(
    url: EnvConfig.supabaseUrl,
    publishableKey: EnvConfig.supabaseAnonKey,
  );
  final supabase = Supabase.instance.client;

  final storage = await StorageService.init();
  // Sends the Supabase access token to your own API (FastAPI) as a Bearer token.
  final apiClient = ApiClient(
    tokenProvider: () => supabase.auth.currentSession?.accessToken,
  );

  runApp(App(storage: storage, apiClient: apiClient, supabase: supabase));
}

/// Shown instead of the app when SUPABASE_URL / SUPABASE_ANON_KEY are missing.
class _ConfigErrorApp extends StatelessWidget {
  const _ConfigErrorApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Supabase is not configured.\n\n'
              'Add SUPABASE_URL and SUPABASE_ANON_KEY to frontend/.env, '
              'then stop the app and run it again.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}
