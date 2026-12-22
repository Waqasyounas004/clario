import 'error_messages.dart';

/// What kind of problem it was. Decides the icon and whether a retry makes sense.
enum ErrorKind { network, auth, validation, limit, server, notFound, unknown }

/// An optional button shown next to the message.
enum ErrorAction {
  logInInstead(ErrorMessages.actionLogInInstead),
  tryAgain(ErrorMessages.actionTryAgain),
  logInAgain(ErrorMessages.actionLogInAgain);

  const ErrorAction(this.label);
  final String label;
}

/// The only error type the UI ever sees. [message] is always safe to show.
class AppError implements Exception {
  const AppError(
    this.message, {
    this.kind = ErrorKind.unknown,
    this.canRetry = false,
    this.action,
    this.sessionExpired = false,
    this.silent = false,
  });

  final String message;
  final ErrorKind kind;
  final bool canRetry;
  final ErrorAction? action;

  /// The login is no longer valid: sign out locally and go to the Login screen.
  final bool sessionExpired;

  /// Nothing should be shown (e.g. the user cancelled Google sign-in).
  final bool silent;

  static const AppError unknown = AppError(ErrorMessages.unknown, canRetry: true, action: ErrorAction.tryAgain);

  @override
  String toString() => message;
}
