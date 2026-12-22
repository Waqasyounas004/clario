import 'dart:async';

import 'package:calrio_app/core/errors/app_error.dart';
import 'package:calrio_app/core/errors/error_mapper.dart';
import 'package:calrio_app/core/errors/error_messages.dart';
import 'package:calrio_app/data/services/edge_functions_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

AppError auth(String code, {String message = 'raw supabase text', String? status = '400'}) =>
    ErrorMapper.map(AuthApiException(message, statusCode: status, code: code));

AppError pg(String code) => ErrorMapper.map(PostgrestException(message: 'raw db text', code: code));

AppError http_(int status, [Object? body]) => ErrorMapper.fromHttp(status, body);

/// No technical leftovers in a message the user sees.
void expectClean(AppError e) {
  final m = e.message;
  expect(m, isNot(contains('Exception')));
  expect(m, isNot(contains('null')));
  expect(m, isNot(contains('{')));
  expect(m, isNot(contains('raw')));
  expect(m, isNot(contains('!')));
  expect(m, isNot(matches(RegExp(r'\b[1-5]\d\d\b')))); // no status codes
  expect(m.toLowerCase(), isNot(contains('oops')));
}

void main() {
  group('Supabase Auth codes', () {
    test('invalid_credentials never says which part is wrong', () {
      final e = auth('invalid_credentials');
      expect(e.message, ErrorMessages.invalidCredentials);
      expect(e.kind, ErrorKind.auth);
      expect(e.message.toLowerCase(), isNot(contains('not found')));
    });
    test('user_not_found looks the same as wrong password', () {
      expect(auth('user_not_found').message, ErrorMessages.invalidCredentials);
    });
    for (final code in ['user_already_exists', 'email_exists']) {
      test('$code -> exists + "Log in instead"', () {
        final e = auth(code, status: '422');
        expect(e.message, ErrorMessages.emailExists);
        expect(e.action, ErrorAction.logInInstead);
      });
    }
    test('weak_password (code)', () => expect(auth('weak_password').message, ErrorMessages.weakPassword));
    test('weak_password (AuthWeakPasswordException)', () {
      final e = ErrorMapper.map(
          AuthWeakPasswordException(message: 'Password should contain ...', statusCode: '422', reasons: ['characters']));
      expect(e.message, ErrorMessages.weakPassword);
      expect(e.kind, ErrorKind.validation);
    });
    const rawList = r"""Password should contain at least one character of each: abcdefghijklmnopqrstuvwxyz, ABCDEFGHIJKLMNOPQRSTUVWXYZ, 0123456789, !@#$%^&*()_+-=[]{};':\"|<>?,./`~.""";
    void expectNoCharacterList(AppError e) {
      for (final leak in ['abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ', '0123456789', '!@#']) {
        expect(e.message, isNot(contains(leak)));
      }
    }
    test('weak_password never shows the raw character list (AuthWeakPasswordException, as on Register)', () {
      final e = ErrorMapper.map(
          AuthWeakPasswordException(message: rawList, statusCode: '422', reasons: ['characters']));
      expect(e.message, 'Please choose a stronger password: at least 8 characters with a letter and a number.');
      expectNoCharacterList(e);
    });
    test('weak_password never shows the raw character list (AuthApiException with code)', () {
      final e = ErrorMapper.map(const AuthApiException(rawList, statusCode: '422', code: 'weak_password'));
      expect(e.message, ErrorMessages.weakPassword);
      expectNoCharacterList(e);
    });
    test('weak password text without a code is never shown either', () {
      final e = ErrorMapper.map(const AuthException(rawList, statusCode: '422'));
      expectNoCharacterList(e);
      expect(e.message, ErrorMessages.weakPassword);
    });
    test('leaked password', () {
      final e = ErrorMapper.map(
          AuthWeakPasswordException(message: 'pwned', statusCode: '422', reasons: ['pwned']));
      expect(e.message, ErrorMessages.leakedPassword);
    });
    for (final code in ['over_request_rate_limit', 'over_email_send_rate_limit']) {
      test('$code -> too many attempts', () {
        final e = auth(code, status: '429');
        expect(e.message, 'Too many attempts. Please wait a few minutes and try again.');
        expect(e.kind, ErrorKind.limit);
      });
    }
    test('email_not_confirmed', () => expect(auth('email_not_confirmed').message, ErrorMessages.emailNotConfirmed));
    test('signup_disabled', () => expect(auth('signup_disabled').message, ErrorMessages.signupDisabled));
    for (final code in ['session_expired', 'refresh_token_not_found', 'session_not_found', 'bad_jwt']) {
      test('$code -> session expired', () {
        final e = auth(code, status: '401');
        expect(e.message, 'Your session has expired. Please log in again.');
        expect(e.sessionExpired, isTrue);
      });
    }
    test('AuthSessionMissingException -> session expired', () {
      expect(ErrorMapper.map(AuthSessionMissingException()).sessionExpired, isTrue);
    });
    test('same_password', () => expect(auth('same_password').message, ErrorMessages.samePassword));
    test('validation_failed', () => expect(auth('validation_failed').message, ErrorMessages.invalidInput));
    test('email_address_invalid', () => expect(auth('email_address_invalid').message, ErrorMessages.invalidEmail));
    test('otp_expired (old reset link)', () => expect(auth('otp_expired').message, ErrorMessages.linkExpired));
    test('flow_state_not_found (link from another browser)',
        () => expect(auth('flow_state_not_found').message, ErrorMessages.linkInvalid));
    test('Google sign-in cancelled -> silent', () {
      final e = ErrorMapper.map(const AuthException('The user denied the request', code: 'access_denied'));
      expect(e.silent, isTrue);
    });
    test('cancel text without code -> silent', () {
      expect(ErrorMapper.map(const AuthException('User cancelled the sign-in')).silent, isTrue);
    });
    test('older servers without a code: "Invalid login credentials"', () {
      expect(ErrorMapper.map(const AuthException('Invalid login credentials', statusCode: '400')).message,
          ErrorMessages.invalidCredentials);
    });
    test('network failure inside Supabase Auth -> offline', () {
      expect(ErrorMapper.map(AuthRetryableFetchException()).message, ErrorMessages.offline);
    });
    test('Supabase Auth 5xx -> server error', () {
      final e = ErrorMapper.map(AuthRetryableFetchException(statusCode: '503'));
      expect(e.kind, ErrorKind.server);
      expect(e.canRetry, isTrue);
    });
    test('unknown auth code never shows the raw text', () {
      final e = auth('some_new_code', message: 'Internal: SELECT * FROM auth.users failed');
      expect(e.message, ErrorMessages.unknown);
      expectClean(e);
    });
  });

  group('Facebook sign-in', () {
    // Errors arrive from the redirect URL: AuthException(error_description, code: error).
    test('user cancels -> silent', () {
      final e = ErrorMapper.map(const AuthException('Permissions error', code: 'access_denied', statusCode: '403'));
      expect(e.silent, isTrue);
    });
    test('account without email -> clear message', () {
      final e = ErrorMapper.map(const AuthException('Error getting user email from external provider',
          code: 'server_error', statusCode: 'unexpected_failure'));
      expect(e.message,
          "We couldn't get an email address from Facebook. Please sign up with email or Google instead.");
      expect(e.silent, isFalse);
    });
    for (final text in [
      'App not active: This app is not currently accessible and the app developer is aware of the issue.',
      "This app isn't available. This app needs at least one supported permission.",
      'App is in development mode and you do not have access to it.',
    ]) {
      test('Development mode without a role: "${text.substring(0, 20)}..."', () {
        final e = ErrorMapper.map(AuthException(text, code: 'server_error'));
        expect(e.message, ErrorMessages.facebookAppInTesting);
        expectClean(e);
      });
    }
    test('a generic "not available" error is NOT mistaken for Facebook testing mode', () {
      final e = ErrorMapper.map(const AuthException('Service is not available', statusCode: '503'));
      expect(e.message, isNot(ErrorMessages.facebookAppInTesting));
    });
    test('Facebook page could not open', () {
      expect(ErrorMessages.facebookFailed, "Facebook sign-in didn't work. Please try again.");
    });
  });

  group('PostgREST', () {
    test('23514 check constraint', () => expect(pg('23514').message, ErrorMessages.invalidInput));
    test('23505 duplicate', () => expect(pg('23505').message, ErrorMessages.duplicate));
    test('42501 permission', () => expect(pg('42501').message, ErrorMessages.noPermission));
    test('PGRST116 not found', () => expect(pg('PGRST116').kind, ErrorKind.notFound));
    test('PGRST301 expired JWT -> session expired', () => expect(pg('PGRST301').sessionExpired, isTrue));
    test('unknown db code never leaks', () => expectClean(pg('XX000')));
  });

  group('HTTP (FastAPI + Edge Functions)', () {
    test('400 keeps a plain server text, capitalised', () {
      final e = http_(400, {'error': 'title must contain letters, not only symbols or numbers.'});
      expect(e.message, 'Title must contain letters, not only symbols or numbers.');
      expect(e.kind, ErrorKind.validation);
    });
    test('400 with technical text -> generic', () {
      expect(http_(400, {'error': 'url must be a public http:// or https:// address.'}).message,
          ErrorMessages.badRequest);
    });
    test('401 -> session expired', () {
      final e = http_(401, {'error': 'Invalid JWT'});
      expect(e.sessionExpired, isTrue);
      expect(e.action, ErrorAction.logInAgain);
    });
    test('403', () => expect(http_(403).message, ErrorMessages.noPermission));
    test('404', () => expect(http_(404, {'detail': 'Not Found'}).kind, ErrorKind.notFound));
    test('408 -> timeout', () => expect(http_(408).message, ErrorMessages.timeout));
    test('413', () => expect(http_(413).message, ErrorMessages.tooLarge));
    test('422 human detail string is shown', () {
      expect(http_(422, {'detail': 'Text is too short. Write at least 10 characters.'}).message,
          'Text is too short. Write at least 10 characters.');
    });
    test('422 raw pydantic list is never shown', () {
      final e = http_(422, {
        'detail': [
          {'type': 'string_too_short', 'loc': ['body', 'text'], 'msg': 'String should have at least 10 characters'}
        ]
      });
      expect(e.message, ErrorMessages.invalidInput);
    });
    test('422 pydantic library English is never shown', () {
      expect(http_(422, {'detail': 'Input should be a valid integer'}).message, ErrorMessages.invalidInput);
    });
    test('429 daily limit text from the Edge Function', () {
      final e = http_(429, {'error': "You've reached today's limit of 60 AI explanations. Try again tomorrow."});
      expect(e.kind, ErrorKind.limit);
      expect(e.message, contains('limit'));
      expect(e.canRetry, isFalse);
    });
    test('429 without text', () => expect(http_(429).message, ErrorMessages.tooManyRequests));
    test('500 never shows server text', () {
      final e = http_(500, {'detail': 'Traceback (most recent call last): KeyError'});
      expect(e.message, ErrorMessages.serverError);
      expect(e.canRetry, isTrue);
    });
    test('502 with provider details -> generic', () {
      final e = http_(502, {'detail': 'News providers failed: gnews: HTTP 429'});
      expect(e.message, ErrorMessages.serviceUnavailable);
      expectClean(e);
    });
    test('503', () => expect(http_(503).kind, ErrorKind.server));
    test('504 -> timeout', () => expect(http_(504).message, ErrorMessages.timeout));
    test('FunctionException uses the same rules', () {
      final e = ErrorMapper.map(const FunctionException(status: 429, details: {'error': 'Too many requests.'}));
      expect(e.kind, ErrorKind.limit);
    });
    test('every status gives a clean message', () {
      for (final s in [400, 401, 403, 404, 405, 408, 409, 413, 422, 429, 500, 501, 502, 503, 504, 599]) {
        expectClean(http_(s, {'detail': 'raw {json} null Exception 500'}));
      }
    });
  });

  group('Network', () {
    test('no internet (ClientException, also on web)', () {
      final e = ErrorMapper.map(http.ClientException('XMLHttpRequest error.'));
      expect(e.message, "You're offline. Check your internet connection and try again.");
      expect(e.kind, ErrorKind.network);
      expect(e.canRetry, isTrue);
    });
    test('Edge Function fetch failed -> offline', () {
      expect(ErrorMapper.map(const FunctionsFetchException(details: 'socket')).message, ErrorMessages.offline);
    });
    test('timeout', () {
      final e = ErrorMapper.map(TimeoutException('after 20s'));
      expect(e.message, 'This is taking longer than usual. Please try again.');
    });
    test('EdgeFunctionUnavailable keeps the mapped message', () {
      expect(ErrorMapper.map(EdgeFunctionUnavailable(ErrorMapper.offline)).message, ErrorMessages.offline);
    });
  });

  group('Unknown errors never leak', () {
    final secrets = <Object>[
      Exception('password=hunter2 at line 42'),
      StateError('Bad state: null'),
      const FormatException('Unexpected character {"detail": ...}'),
      ArgumentError('Invalid argument(s): null'),
      'a plain string error',
      42,
    ];
    for (final s in secrets) {
      test('${s.runtimeType}', () {
        final e = ErrorMapper.map(s);
        expect(e.message, 'Something went wrong. Please try again.');
        expect(e.kind, ErrorKind.unknown);
        expectClean(e);
      });
    }
    test('an AppError passes through unchanged', () {
      const e = AppError('Custom.', kind: ErrorKind.limit);
      expect(identical(ErrorMapper.map(e), e), isTrue);
    });
  });

  group('Style guide', () {
    const all = [
      ErrorMessages.unknown, ErrorMessages.offline, ErrorMessages.timeout, ErrorMessages.serverError,
      ErrorMessages.serviceUnavailable, ErrorMessages.badRequest, ErrorMessages.invalidInput,
      ErrorMessages.tooLarge, ErrorMessages.notFound, ErrorMessages.noPermission, ErrorMessages.duplicate,
      ErrorMessages.tooManyRequests, ErrorMessages.dailyLimit, ErrorMessages.sessionExpired,
      ErrorMessages.invalidCredentials, ErrorMessages.emailExists, ErrorMessages.weakPassword,
      ErrorMessages.leakedPassword, ErrorMessages.samePassword, ErrorMessages.tooManyAttempts,
      ErrorMessages.emailNotConfirmed, ErrorMessages.signupDisabled, ErrorMessages.invalidEmail,
      ErrorMessages.linkExpired, ErrorMessages.linkInvalid, ErrorMessages.googleFailed,
      ErrorMessages.loginFailed, ErrorMessages.signupFailed, ErrorMessages.deleteFailed,
      ErrorMessages.newsUnavailable, ErrorMessages.resetLinkSent, ErrorMessages.passwordUpdated,
      ErrorMessages.pageNotFound, ErrorMessages.facebookFailed, ErrorMessages.facebookNoEmail,
      ErrorMessages.facebookAppInTesting,
    ];
    test('max 2 sentences, sentence case, full stop, no "!" or "Oops"', () {
      for (final m in all) {
        expect(m.split(RegExp(r'[.?](\s|$)')).where((p) => p.trim().isNotEmpty).length, lessThanOrEqualTo(2),
            reason: m);
        expect(m[0], m[0].toUpperCase(), reason: m);
        expect(m.endsWith('.'), isTrue, reason: m);
        expect(m.contains('!'), isFalse, reason: m);
        expect(m.toLowerCase().contains('oops'), isFalse, reason: m);
      }
    });
  });
}
