import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../core/routes/app_routes.dart';
import '../../core/routes/route_generator.dart';
import '../../viewmodels/auth_viewmodel.dart';

/// Sits above the Navigator (MaterialApp.builder) and reacts to login changes that can
/// happen on any screen:
/// - session expired          -> Login screen (it shows "Your session has expired ...")
/// - password-reset link used -> "Set new password" screen
class AuthEventListener extends StatefulWidget {
  const AuthEventListener({super.key, required this.child});

  final Widget child;

  @override
  State<AuthEventListener> createState() => _AuthEventListenerState();
}

class _AuthEventListenerState extends State<AuthEventListener> {
  late final AuthViewModel _vm;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _vm = context.read<AuthViewModel>();
    _vm.addListener(_onChange);
    _onChange(); // an event may already be waiting (e.g. the app was opened by the reset link)
  }

  void _onChange() {
    if (_scheduled || !(_vm.sessionExpiredPending || _vm.passwordRecoveryPending)) return;
    _scheduled = true;
    // Navigate after the current frame, when the Navigator is ready.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final nav = RouteGenerator.navigatorKey.currentState;
      if (!mounted || nav == null) return;
      if (_vm.passwordRecoveryPending) {
        _vm.startPasswordRecovery();
        nav.pushNamedAndRemoveUntil(AppRoutes.resetPassword, (_) => false);
      } else if (_vm.sessionExpiredPending) {
        _vm.consumeSessionExpired();
        nav.pushNamedAndRemoveUntil(AppRoutes.login, (_) => false);
      }
    });
  }

  @override
  void dispose() {
    _vm.removeListener(_onChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
