import 'package:flutter/material.dart';

import '../../core/constants/input_limits.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/validators.dart';

/// Live password rules under the Register password field:
///   ✓ 8+ characters   ✓ a letter   ✓ a number
class PasswordChecklist extends StatelessWidget {
  const PasswordChecklist({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final p = value.text;
        return Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Rule(ok: Validators.hasMinLength(p), text: '${InputLimits.passwordMin}+ characters'),
              _Rule(ok: Validators.hasLetter(p), text: 'a letter'),
              _Rule(ok: Validators.hasDigit(p), text: 'a number'),
            ],
          ),
        );
      },
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.ok, required this.text});

  final bool ok;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.success : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: '$text ${ok ? 'done' : 'missing'}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 16, color: color),
          const SizedBox(width: 4),
          Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color)),
        ],
      ),
    );
  }
}
