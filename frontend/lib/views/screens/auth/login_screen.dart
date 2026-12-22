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
import 'forgot_password_dialog.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with AuthRedirectMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  /// No red errors while the user types for the first time; live checks after the first submit.
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return; // no double submits (e.g. pressing Enter twice)
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    // On success AuthRedirectMixin opens Home. The password is sent exactly as typed.
    // Errors are shown in the banner above the button (see build).
    await vm.login(InputSanitizer.email(_emailCtrl.text), _passwordCtrl.text);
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
        context.read<AuthViewModel>().clearLoginNotice();
    }
  }

  Future<void> _forgotPassword() async {
    final vm = context.read<AuthViewModel>();
    if (vm.isBusy) return;
    await showForgotPasswordDialog(context, initialEmail: _emailCtrl.text);
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = context.select<AuthViewModel, bool>((vm) => vm.isBusy);
    // The login error, or a notice from elsewhere (session expired, Google sign-in problem).
    final error = context.select<AuthViewModel, AppError?>((vm) => vm.error ?? vm.loginNotice);

    return AuthScaffold(
      title: AppStrings.loginTitle,
      subtitle: AppStrings.loginSubtitle,
      footer: AuthSwitchLink(
        question: AppStrings.noAccount,
        action: AppStrings.signUp,
        onTap: () => Navigator.pushReplacementNamed(context, AppRoutes.register),
      ),
      child: Form(
        key: _formKey,
        autovalidateMode: _autovalidate,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CustomTextField(
                controller: _emailCtrl,
                label: AppStrings.email,
                prefixIcon: Icons.email_outlined,
                keyboardType: TextInputType.emailAddress,
                validator: Validators.email,
                maxLength: InputLimits.emailMax,
                autofillHints: const [AutofillHints.email, AutofillHints.username],
                autocorrect: false,
                enabled: !isBusy,
              ),
              const SizedBox(height: 16),
              CustomTextField(
                controller: _passwordCtrl,
                label: AppStrings.password,
                prefixIcon: Icons.lock_outline,
                isPassword: true,
                // Login only checks "required": older accounts may have 6-character passwords.
                validator: Validators.loginPassword,
                maxLength: InputLimits.passwordMax,
                autofillHints: const [AutofillHints.password],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                enabled: !isBusy,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: isBusy ? null : _forgotPassword,
                  child: const Text(AppStrings.forgotPassword),
                ),
              ),
              const SizedBox(height: 8),
              if (error != null) ...[
                ErrorBanner(error: error, onAction: _onAction),
                const SizedBox(height: 16),
              ],
              CustomButton(label: AppStrings.login, isLoading: isBusy, onPressed: _submit),
              const OrDivider(),
              SocialSignInButtons(isLoading: isBusy, onGoogle: _google, onFacebook: _facebook),
            ],
          ),
        ),
      ),
    );
  }
}
