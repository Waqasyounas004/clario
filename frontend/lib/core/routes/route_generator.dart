import 'package:flutter/material.dart';

import '../../views/screens/auth/login_screen.dart';
import '../../views/screens/auth/register_screen.dart';
import '../../views/screens/auth/reset_password_screen.dart';
import '../errors/error_messages.dart';
import '../../data/models/chat_message.dart';
import '../../data/models/news_article.dart';
import '../../views/screens/chat/chat_screen.dart';
import '../../views/screens/news/news_detail_screen.dart';
import '../../views/screens/main/main_shell.dart';
import '../../views/screens/splash/splash_screen.dart';
import 'app_routes.dart';

class RouteGenerator {
  RouteGenerator._();

  /// Lets code outside the widget tree (session expired, password-reset link) open a screen.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static Route<dynamic> generate(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.splash:
        return _page(const SplashScreen(), settings);
      case AppRoutes.login:
        return _page(const LoginScreen(), settings);
      case AppRoutes.register:
        return _page(const RegisterScreen(), settings);
      case AppRoutes.home:
        return _page(const MainShell(), settings);
      case AppRoutes.resetPassword:
        return _page(const ResetPasswordScreen(), settings);
      case AppRoutes.articleChat:
        final article = settings.arguments;
        if (article is ChatArticle) return _page(ChatScreen.article(article: article), settings);
        return _page(const ChatScreen.general(), settings); // e.g. browser refresh on web
      case AppRoutes.newsDetail:
        return _page(NewsDetailScreen(article: settings.arguments as NewsArticle?), settings);
      default:
        return _page(
          Scaffold(
            appBar: AppBar(),
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(ErrorMessages.pageNotFound, textAlign: TextAlign.center),
              ),
            ),
          ),
          settings,
        );
    }
  }

  static Route<dynamic> _page(Widget child, RouteSettings settings) => PageRouteBuilder(
        settings: settings,
        transitionDuration: const Duration(milliseconds: 450),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, __, ___) => child,
        transitionsBuilder: (_, animation, __, page) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: page,
        ),
      );
}
