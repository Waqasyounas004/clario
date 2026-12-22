import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/constants/input_limits.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../core/utils/validators.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../widgets/auth_redirect_mixin.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/social_buttons.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/error_view.dart';
import '../../widgets/password_checklist.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> with AuthRedirectMixin {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  /// No red errors while the user types for the first time; live checks after the first submit.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return; // no double submits
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    // Name and email are sanitized; the password is sent exactly as typed.
    final result = await vm.register(
      InputSanitizer.clean(_nameCtrl.text),
      InputSanitizer.email(_emailCtrl.text),
      _passwordCtrl.text,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    switch (result) {
      case RegisterResult.success:
        break; // AuthRedirectMixin opens Home.
      case RegisterResult.needsEmailConfirmation:
        messenger.showSnackBar(
          const SnackBar(
            content: Text(AppStrings.confirmEmailSent),
            duration: Duration(seconds: 6),
          ),
        );
        Navigator.pushReplacementNamed(context, AppRoutes.login);
      case RegisterResult.failed:
        break; // shown in the banner above the button
    }
  }

  Future<void> _facebook() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return; // no double taps
    await vm.signInWithFacebook(); // closing the Facebook page shows nothing
  }

  Future<void> _google() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return;
    await vm.signInWithGoogle(); // closing the Google page shows nothing
  }

  void _onAction(ErrorAction action) {
    switch (action) {
      case ErrorAction.tryAgain:
        _submit();
      case ErrorAction.logInInstead:
      case ErrorAction.logInAgain:
        Navigator.pushReplacementNamed(context, AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = context.select<AuthViewModel, bool>((vm) => vm.isBusy);
    final error = context.select<AuthViewModel, AppError?>((vm) => vm.error);

    return AuthScaffold(
      title: AppStrings.registerTitle,
      subtitle: AppStrings.registerSubtitle,
      footer: AuthSwitchLink(
        question: AppStrings.haveAccount,
        action: AppStrings.login,
        onTap: () => Navigator.pushReplacementNamed(context, AppRoutes.login),
      ),
      child: Form(
        key: _formKey,
        autovalidateMode: _autovalidate,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomTextField(
                controller: _nameCtrl,
                label: AppStrings.name,
                prefixIcon: Icons.person_outline,
                validator: Validators.name,
                keyboardType: TextInputType.name,
                textCapitalization: TextCapitalization.words,
                maxLength: InputLimits.nameMax,
                autofillHints: const [AutofillHints.name],
                enabled: !isBusy,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _emailCtrl,
                label: AppStrings.email,
                prefixIcon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
                validator: Validators.email,
                maxLength: InputLimits.emailMax,
                autofillHints: const [AutofillHints.email],
                autocorrect: false,
                enabled: !isBusy,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _passwordCtrl,
                label: AppStrings.password,
                prefixIcon: Icons.lock_outline,
                isPassword: true,
                validator: (v) => Validators.newPassword(v, email: _emailCtrl.text),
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
              CustomButton(label: AppStrings.register, isLoading: isBusy, onPressed: _submit),
              const OrDivider(),
              SocialSignInButtons(isLoading: isBusy, onGoogle: _google, onFacebook: _facebook),
            ],
          ),
        ),
      ),
    );
  }
}
