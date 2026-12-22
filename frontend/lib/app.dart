import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'core/config/env_config.dart';
import 'core/network/api_client.dart';
import 'core/routes/app_routes.dart';
import 'core/routes/route_generator.dart';
import 'core/services/storage_service.dart';
import 'core/theme/app_theme.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/chat_repository.dart';
import 'data/repositories/news_repository.dart';
import 'data/models/comment.dart';
import 'data/services/auth_service.dart';
import 'data/services/bookmark_service.dart';
import 'data/services/comment_service.dart';
import 'data/services/edge_functions_service.dart';
import 'data/services/news_service.dart';
import 'data/services/profile_service.dart';
import 'viewmodels/auth_viewmodel.dart';
import 'viewmodels/bookmarks_viewmodel.dart';
import 'viewmodels/chat_viewmodel.dart';
import 'viewmodels/news_viewmodel.dart';
import 'viewmodels/profile_viewmodel.dart';
import 'views/widgets/auth_event_listener.dart';

/// Root widget. Wires the MVVM layers together:
///   ApiClient -> Service (remote data source) -> Repository -> ViewModel -> View
class App extends StatelessWidget {
  const App({
    super.key,
    required this.storage,
    required this.apiClient,
    required this.supabase,
  });

  final StorageService storage;
  final ApiClient apiClient;
  final SupabaseClient supabase;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        // ---- Data layer ----
        Provider<EdgeFunctionsService>(
          create: (_) => EdgeFunctionsService(supabase),
        ),
        Provider<AuthRepository>(
          create: (ctx) => AuthRepository(AuthService(supabase), ctx.read<EdgeFunctionsService>()),
        ),
        Provider<ChatRepository>(
          create: (ctx) => ChatRepository(ctx.read<EdgeFunctionsService>()),
        ),
        Provider<NewsRepository>(
          create: (ctx) => NewsRepository(NewsService(apiClient), ctx.read<EdgeFunctionsService>()),
        ),

        Provider<ArticleAnalyzer>(create: (ctx) => ctx.read<NewsRepository>()),
        // The explanation level the user chose last (profiles.preferred_level).
        Provider<ProfileService>(create: (_) => ProfileService(supabase)),
        Provider<LevelPreference>(create: (ctx) => ctx.read<ProfileService>()),
        Provider<ProfileApi>(create: (ctx) => ctx.read<ProfileService>()),
        Provider<BookmarkApi>(create: (_) => BookmarkService(supabase)),
        // Comments + reports (Supabase, RLS) with live updates.
        Provider<CommentApi>(create: (_) => CommentService(supabase)),

        // ---- ViewModels ----
        ChangeNotifierProvider<AuthViewModel>(
          create: (ctx) => AuthViewModel(ctx.read<AuthRepository>()),
        ),
        // Chats live in memory only; cleared when the user logs out or changes.
        ChangeNotifierProxyProvider<AuthViewModel, ChatStore>(
          create: (ctx) => ChatStore(ctx.read<ChatRepository>()),
          update: (_, auth, store) => store!..syncUser(auth.user?.id),
        ),
        ChangeNotifierProvider<NewsViewModel>(
          create: (ctx) => NewsViewModel(ctx.read<NewsRepository>(), storage),
        ),
        // Saved articles of the logged-in user (cards, detail screen, Profile).
        ChangeNotifierProxyProvider<AuthViewModel, BookmarksViewModel>(
          create: (ctx) => BookmarksViewModel(ctx.read<BookmarkApi>()),
          update: (_, auth, vm) => vm!..syncUser(auth.user?.id),
        ),
        // Profile (name, photo, preferences); also applies the profile's news country at login.
        ChangeNotifierProxyProvider<AuthViewModel, ProfileViewModel>(
          create: (ctx) =>
              ProfileViewModel(ctx.read<ProfileApi>(), ctx.read<LevelPreference>(), ctx.read<NewsViewModel>()),
          update: (_, auth, vm) => vm!..syncUser(auth.user),
        ),
      ],
      child: MaterialApp(
        title: EnvConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeMode.light, // the design is light-only
        navigatorKey: RouteGenerator.navigatorKey,
        initialRoute: AppRoutes.splash,
        onGenerateRoute: RouteGenerator.generate,
        builder: (context, child) => AuthEventListener(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}
