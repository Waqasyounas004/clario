import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/config/env_config.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../widgets/app_logo.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  /// Keep the splash visible long enough for the intro animation to play.
  static const _minDisplayTime = Duration(milliseconds: 2400);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..forward();

  late final Animation<double> _logoScale = Tween<double>(begin: 0.85, end: 1).animate(
    CurvedAnimation(parent: _controller, curve: const Interval(0, 0.6, curve: Curves.easeOutCubic)),
  );
  late final Animation<double> _logoFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.3, curve: Curves.easeOut),
  );
  late final Animation<double> _textFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.35, 0.8, curve: Curves.easeOut),
  );
  late final Animation<Offset> _textSlide = Tween<Offset>(
    begin: const Offset(0, 0.4),
    end: Offset.zero,
  ).animate(_textFade);
  late final Animation<double> _footerFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.7, 1, curve: Curves.easeOut),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final minDelay = Future<void>.delayed(_minDisplayTime);
    final vm = context.read<AuthViewModel>();
    final loggedIn = await vm.restoreSession();
    await minDelay;
    // Opened by the password-reset link: AuthEventListener already shows "Set new password".
    if (!mounted || vm.inPasswordRecovery) return;
    Navigator.pushReplacementNamed(context, loggedIn ? AppRoutes.home : AppRoutes.login);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            FadeTransition(
              opacity: _logoFade,
              child: ScaleTransition(scale: _logoScale, child: const AppLogo(size: 72)),
            ),
            const SizedBox(height: AppSpacing.xl),
            FadeTransition(
              opacity: _textFade,
              child: SlideTransition(
                position: _textSlide,
                child: Column(
                  children: [
                    Text(
                      EnvConfig.appName,
                      style: textTheme.displaySmall?.copyWith(color: AppColors.ink, letterSpacing: -0.5),
                    ),
                    const SizedBox(height: AppSpacing.s),
                    Text(AppStrings.tagline, style: textTheme.bodyLarge?.copyWith(color: AppColors.textMuted)),
                  ],
                ),
              ),
            ),
            const Spacer(flex: 3),
            FadeTransition(
              opacity: _footerFade,
              child: const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  }
}
