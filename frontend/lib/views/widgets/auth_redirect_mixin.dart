import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../core/routes/app_routes.dart';
import '../../viewmodels/auth_viewmodel.dart';

/// For the login / sign-up screens: goes to Home as soon as a user is
/// logged in, whether by email, sign-up or returning from Google.
mixin AuthRedirectMixin<T extends StatefulWidget> on State<T> {
  late final AuthViewModel _authVm;
  bool _redirected = false;

  @override
  void initState() {
    super.initState();
    _authVm = context.read<AuthViewModel>();
    _authVm.addListener(_onAuthChanged);
    // An error from another screen (e.g. a failed sign-up) must not show up here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _authVm.clearError();
    });
  }

  void _onAuthChanged() {
    // The password-reset link also logs the user in: the app opens "Set new password" instead.
    if (_redirected || !mounted || !_authVm.isLoggedIn || _authVm.inPasswordRecovery) return;
    _redirected = true;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.home, (_) => false);
  }

  @override
  void dispose() {
    _authVm.removeListener(_onAuthChanged);
    super.dispose();
  }
}
