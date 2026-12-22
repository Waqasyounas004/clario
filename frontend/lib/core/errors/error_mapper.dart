import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        AuthRetryableFetchException,
        AuthSessionMissingException,
        AuthWeakPasswordException,
        FunctionException,
        FunctionsFetchException,
        PostgrestException;

import 'app_error.dart';
import 'error_messages.dart';
import 'session_events.dart';

/// Turns ANY exception into an [AppError] whose message is safe to show.
///
/// - [map]    pure mapping (used by the unit tests).
/// - [handle] [map] + reports an expired session, so the app signs out and opens Login.
///
/// Unknown errors never leak their text: the user sees [ErrorMessages.unknown] and the real
/// error is printed with debugPrint in debug builds only.
class ErrorMapper {
  ErrorMapper._();

  // ------------------------------------------------------------------ ready-made errors
  static const AppError offline =
      AppError(ErrorMessages.offline, kind: ErrorKind.network, canRetry: true, action: ErrorAction.tryAgain);
  static const AppError timeout =
      AppError(ErrorMessages.timeout, kind: ErrorKind.network, canRetry: true, action: ErrorAction.tryAgain);
  static const AppError serverError =
      AppError(ErrorMessages.serverError, kind: ErrorKind.server, canRetry: true, action: ErrorAction.tryAgain);
  static const AppError serviceUnavailable =
      AppError(ErrorMessages.serviceUnavailable, kind: ErrorKind.server, canRetry: true, action: ErrorAction.tryAgain);
  static const AppError sessionExpired = AppError(ErrorMessages.sessionExpired,
      kind: ErrorKind.auth, action: ErrorAction.logInAgain, sessionExpired: true);
  static const AppError invalidInput = AppError(ErrorMessages.invalidInput, kind: ErrorKind.validation);
  static const AppError noPermission = AppError(ErrorMessages.noPermission, kind: ErrorKind.auth);
  static const AppError notFound = AppError(ErrorMessages.notFound, kind: ErrorKind.notFound);
  static const AppError tooManyAttempts = AppError(ErrorMessages.tooManyAttempts, kind: ErrorKind.limit);
  static const AppError cancelled = AppError('', silent: true);

  static AppError handle(Object error, [StackTrace? stack]) {
    final result = map(error, stack);
    if (result.sessionExpired) SessionEvents.reportExpired(result);
    return result;
  }

  static AppError map(Object error, [StackTrace? stack]) {
    if (error is AppError) return error;
    _log(error, stack);

    // Network first (FunctionsFetchException is also a FunctionException).
    if (error is TimeoutException) return timeout;
    if (error is FunctionsFetchException) return offline;
    if (error is http.ClientException) return offline; // includes "XMLHttpRequest error" on web
    if (_isSocketError(error)) return offline;

    if (error is AuthException) return _auth(error);
    if (error is PostgrestException) return _postgrest(error);
    if (error is FunctionException) return fromHttp(error.status, error.details);

    return AppError.unknown;
  }

  // ------------------------------------------------------------------ HTTP (FastAPI + Edge Functions)

  /// [body] is the decoded JSON body: FastAPI `{detail}` or Edge Function `{error}`.
  static AppError fromHttp(int status, Object? body) {
    final serverText = readableServerText(body);
    switch (status) {
      case 400:
        return AppError(serverText ?? ErrorMessages.badRequest, kind: ErrorKind.validation);
      case 401:
        return sessionExpired;
      case 403:
        return noPermission;
      case 404:
        return notFound;
      case 408:
        return timeout;
      case 413:
        return const AppError(ErrorMessages.tooLarge, kind: ErrorKind.validation);
      case 422:
        return AppError(serverText ?? ErrorMessages.invalidInput, kind: ErrorKind.validation);
      case 429:
        return AppError(serverText ?? ErrorMessages.tooManyRequests, kind: ErrorKind.limit);
      case 502:
      case 503:
        return serviceUnavailable;
      case 504:
        return timeout;
    }
    if (status == 0) return offline;
    if (status >= 500) return serverError;
    if (status >= 400) return AppError(serverText ?? ErrorMessages.badRequest, kind: ErrorKind.validation);
    return AppError.unknown;
  }

  static final RegExp _technical = RegExp(
    r'[{}\[\]<>_\\|]|https?:|exception|error:|traceback|\bnull\b|\bnone\b|\bjson\b|\bhttp\b|'
    r'should have|should be|input should|field required|value error|type=|\bapi\b|supabase|gemini|gnews',
    caseSensitive: false,
  );

  /// The server's own message when it is short, plain and human; otherwise null.
  /// The raw pydantic list is never shown.
  @visibleForTesting
  static String? readableServerText(Object? body) {
    Object? raw = body;
    if (body is Map) raw = body['detail'] ?? body['error'] ?? body['message'];
    if (raw is List) return null; // e.g. a pydantic error list
    if (raw is! String) return null;
    var text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty || text.length > 180 || _technical.hasMatch(text)) return null;
    text = text[0].toUpperCase() + text.substring(1);
    if (!RegExp(r'[.?]$').hasMatch(text)) text = '$text.';
    return text;
  }

  // ------------------------------------------------------------------ Supabase Auth

  static AppError _auth(AuthException e) {
    if (e is AuthRetryableFetchException) {
      final status = int.tryParse(e.statusCode ?? '');
      return status != null && status >= 500 ? serverError : offline;
    }
    if (e is AuthSessionMissingException) return sessionExpired;
    if (e is AuthWeakPasswordException) {
      return AppError(
        e.reasons.contains('pwned') ? ErrorMessages.leakedPassword : ErrorMessages.weakPassword,
        kind: ErrorKind.validation,
      );
    }

    // Facebook (errors from the redirect URL; checked before the codes, which are generic there).
    final text = e.message.toLowerCase();
    if (text.contains('error getting user email')) {
      return const AppError(ErrorMessages.facebookNoEmail, kind: ErrorKind.auth);
    }
    if (_facebookAppInTesting.hasMatch(text)) {
      return const AppError(ErrorMessages.facebookAppInTesting, kind: ErrorKind.auth);
    }

    switch (e.code) {
      case 'invalid_credentials':
      case 'user_not_found': // never reveal which part was wrong
        return const AppError(ErrorMessages.invalidCredentials, kind: ErrorKind.auth);
      case 'user_already_exists':
      case 'email_exists':
        return const AppError(ErrorMessages.emailExists, kind: ErrorKind.auth, action: ErrorAction.logInInstead);
      case 'weak_password':
        return const AppError(ErrorMessages.weakPassword, kind: ErrorKind.validation);
      case 'same_password':
        return const AppError(ErrorMessages.samePassword, kind: ErrorKind.validation);
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
      case 'over_sms_send_rate_limit':
        return tooManyAttempts;
      case 'email_not_confirmed':
        return const AppError(ErrorMessages.emailNotConfirmed, kind: ErrorKind.auth);
      case 'signup_disabled':
      case 'email_provider_disabled':
        return const AppError(ErrorMessages.signupDisabled, kind: ErrorKind.auth);
      case 'session_expired':
      case 'session_not_found':
      case 'refresh_token_not_found':
      case 'refresh_token_already_used':
      case 'bad_jwt':
      case 'invalid_jwt':
      case 'no_authorization':
        return sessionExpired;
      case 'validation_failed':
        return invalidInput;
      case 'email_address_invalid':
        return const AppError(ErrorMessages.invalidEmail, kind: ErrorKind.validation);
      case 'otp_expired':
        return const AppError(ErrorMessages.linkExpired, kind: ErrorKind.auth);
      case 'flow_state_not_found':
      case 'flow_state_expired':
      case 'bad_code_verifier':
        return const AppError(ErrorMessages.linkInvalid, kind: ErrorKind.auth);
      case 'access_denied': // Google sign-in cancelled by the user
        return cancelled;
      case 'request_timeout':
        return timeout;
    }

    // Older servers / errors from a redirect URL have no code: match the text instead.
    final m = e.message.toLowerCase();
    if (m.contains('cancel') || m.contains('access_denied')) return cancelled;
    if (m.contains('invalid login credentials')) {
      return const AppError(ErrorMessages.invalidCredentials, kind: ErrorKind.auth);
    }
    if (m.contains('already registered')) {
      return const AppError(ErrorMessages.emailExists, kind: ErrorKind.auth, action: ErrorAction.logInInstead);
    }
    if (m.contains('email not confirmed')) {
      return const AppError(ErrorMessages.emailNotConfirmed, kind: ErrorKind.auth);
    }
    if (m.contains('rate limit')) return tooManyAttempts;
    if (m.contains('password should') || m.contains('weak password') || m.contains('password is too weak')) {
      return const AppError(ErrorMessages.weakPassword, kind: ErrorKind.validation);
    }
    if (m.contains('code verifier') || m.contains('flow state')) {
      return const AppError(ErrorMessages.linkInvalid, kind: ErrorKind.auth);
    }

    final status = int.tryParse(e.statusCode ?? '');
    if (status != null) {
      if (status == 429) return tooManyAttempts;
      if (status >= 500) return serverError;
    }
    return AppError.unknown;
  }

  /// Meta's texts when a Development-mode app is used by someone without a role in the app.
  static final RegExp _facebookAppInTesting = RegExp(
    r"app (is )?not active|app isn't available|app is not available|app is not currently accessible|"
    r'app (is )?(still )?in development( mode)?|app_not_setup|app not set up|testers? of this app',
  );

  // ------------------------------------------------------------------ PostgREST (database)

  static AppError _postgrest(PostgrestException e) {
    switch (e.code) {
      case '23514': // CHECK constraint
      case '23502': // NOT NULL
      case '22001': // value too long
        return invalidInput;
      case '23505':
        return const AppError(ErrorMessages.duplicate, kind: ErrorKind.validation);
      case '42501':
        return noPermission;
      case 'PGRST116':
        return notFound;
      case 'PT429': // raised by a database trigger, e.g. the daily comment limit
        return AppError(
          e.message.isNotEmpty && e.message.length < 200 && !e.message.contains('_')
              ? e.message
              : ErrorMessages.dailyLimit,
          kind: ErrorKind.limit,
        );
      case 'PGRST301':
      case 'PGRST303':
      case '401':
        return sessionExpired;
    }
    final status = int.tryParse(e.code ?? '');
    if (status != null && status >= 400 && status < 600) return fromHttp(status, null);
    return AppError.unknown;
  }

  // ------------------------------------------------------------------ helpers

  /// SocketException / HandshakeException live in dart:io (not on web), so match by name.
  static bool _isSocketError(Object e) {
    final name = e.runtimeType.toString();
    return name == 'SocketException' || name == 'HandshakeException' || name == 'HttpException';
  }

  static void _log(Object error, StackTrace? stack) {
    if (!kDebugMode) return;
    debugPrint('[ErrorMapper] ${error.runtimeType}: $error');
    if (stack != null) debugPrint(stack.toString());
  }
}
