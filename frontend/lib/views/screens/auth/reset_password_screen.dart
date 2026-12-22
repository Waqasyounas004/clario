import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/constants/input_limits.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/validators.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/error_view.dart';
import '../../widgets/password_checklist.dart';

/// Opened by the password-reset email link (AuthChangeEvent.passwordRecovery).
/// Same password rules as sign-up (Step 4).
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;

  @override
  void initState() {
    super.initState();
    final vm = context.read<AuthViewModel>();
    vm.startPasswordRecovery();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) vm.clearError();
    });
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return;
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    final ok = await vm.updatePassword(_passwordCtrl.text); // sent exactly as typed
    if (!ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(ErrorMessages.passwordUpdated)),
    );
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.home, (_) => false);
  }

  void _onAction(ErrorAction action) {
    if (action == ErrorAction.tryAgain) _submit();
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = context.select<AuthViewModel, bool>((vm) => vm.isBusy);
    final error = context.select<AuthViewModel, AppError?>((vm) => vm.error);
    final email = context.select<AuthViewModel, String>((vm) => vm.user?.email ?? '');

    return AuthScaffold(
      title: AppStrings.newPasswordTitle,
      subtitle: AppStrings.newPasswordSubtitle,
      footer: const SizedBox.shrink(),
      child: Form(
        key: _formKey,
        autovalidateMode: _autovalidate,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomTextField(
                controller: _passwordCtrl,
                label: AppStrings.newPassword,
                prefixIcon: Icons.lock_outline,
                isPassword: true,
                validator: (v) => Validators.newPassword(v, email: email),
                maxLength: InputLimits.passwordMax,
                autofillHints: const [AutofillHints.newPassword],
                enabled: !isBusy,
              ),
              PasswordChecklist(controller: _passwordCtrl),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _confirmCtrl,
                label: AppStrings.confirmPassword,
                prefixIcon: Icons.lock_reset_outlined,
                isPassword: true,
                validator: (v) => Validators.confirmPassword(v, _passwordCtrl.text),
                maxLength: InputLimits.passwordMax,
                autofillHints: const [AutofillHints.newPassword],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                enabled: !isBusy,
              ),
              const SizedBox(height: 28),
              if (error != null) ...[
                ErrorBanner(error: error, onAction: _onAction),
                const SizedBox(height: 16),
              ],
              CustomButton(label: AppStrings.savePassword, isLoading: isBusy, onPressed: _submit),
            ],
          ),
        ),
      ),
    );
  }
}
