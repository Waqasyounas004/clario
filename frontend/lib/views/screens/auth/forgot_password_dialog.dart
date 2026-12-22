import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/constants/input_limits.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../core/utils/validators.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/error_view.dart';

/// "Forgot password?" dialog. Always ends with the same message, so it never reveals
/// whether an account exists for the email.
Future<void> showForgotPasswordDialog(BuildContext context, {String initialEmail = ''}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ForgotPasswordDialog(initialEmail: initialEmail),
  );
}

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.initialEmail});

  final String initialEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _emailCtrl = TextEditingController(text: widget.initialEmail.trim());
  AutovalidateMode _autovalidate = AutovalidateMode.disabled;
  bool _sending = false;
  bool _sent = false;
  AppError? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    setState(() => _autovalidate = AutovalidateMode.onUserInteraction);
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await context.read<AuthViewModel>().sendPasswordReset(InputSanitizer.email(_emailCtrl.text));
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      _sent = error == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_sent) {
      return AlertDialog(
        icon: const Icon(Icons.mark_email_read_outlined),
        title: const Text(AppStrings.resetTitle),
        content: const Text(ErrorMessages.resetLinkSent),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text(AppStrings.ok)),
        ],
      );
    }

    return AlertDialog(
      title: const Text(AppStrings.resetTitle),
      content: Form(
        key: _formKey,
        autovalidateMode: _autovalidate,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(AppStrings.resetIntro),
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
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              enabled: !_sending,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(error: _error!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: const Text(AppStrings.cancel),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: _sending
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text(AppStrings.resetSend),
        ),
      ],
    );
  }
}
