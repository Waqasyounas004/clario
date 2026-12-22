import 'package:flutter/material.dart';

import '../../core/errors/app_error.dart';
import '../../core/errors/error_messages.dart';

/// Icon that matches the kind of error (offline vs server vs other).
IconData errorIcon(ErrorKind kind) => switch (kind) {
      ErrorKind.network => Icons.wifi_off_rounded,
      ErrorKind.server => Icons.cloud_off_rounded,
      ErrorKind.limit => Icons.hourglass_bottom_rounded,
      ErrorKind.auth => Icons.lock_outline_rounded,
      ErrorKind.notFound => Icons.search_off_rounded,
      _ => Icons.error_outline_rounded,
    };

/// A whole screen (or section) failed to load: icon + message + Retry.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry});

  final AppError error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(errorIcon(error.kind), size: 40, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(error.message, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
            if (onRetry != null && error.canRetry) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text(ErrorMessages.actionRetry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A form failed (login, sign-up, check ...): shown above the submit button,
/// with the error's action button when there is one ("Log in instead", "Try again").
class ErrorBanner extends StatelessWidget {
  const ErrorBanner({super.key, required this.error, this.onAction, this.info = false});

  final AppError error;
  final ValueChanged<ErrorAction>? onAction;

  /// Calm blue style for notices that are not failures (e.g. "Your password has been updated.").
  final bool info;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = info ? scheme.secondaryContainer : scheme.errorContainer;
    final fg = info ? scheme.onSecondaryContainer : scheme.onErrorContainer;
    final action = error.action;

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Icon(info ? Icons.info_outline_rounded : errorIcon(error.kind), color: fg, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(error.message, style: TextStyle(color: fg))),
            if (action != null && onAction != null)
              TextButton(
                onPressed: () => onAction!(action),
                style: TextButton.styleFrom(foregroundColor: fg),
                child: Text(action.label, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Background problems (refresh failed, explain failed, delete failed): snackbar with
/// "Retry" when the action can be retried. Silent errors show nothing.
void showErrorSnackBar(BuildContext context, AppError error, {VoidCallback? onRetry}) {
  if (error.silent) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(error.message),
        action: onRetry != null && error.canRetry
            ? SnackBarAction(label: ErrorMessages.actionRetry, onPressed: onRetry)
            : null,
      ),
    );
}
