import 'dart:convert';

import '../constants/app_strings.dart';
import '../constants/input_limits.dart';
import 'input_sanitizer.dart';

/// Form validators. Every text validator checks the SANITIZED value
/// (see [InputSanitizer]), so what is validated is exactly what is sent.
/// Limits come from [InputLimits].
class Validators {
  Validators._();

  // ------------------------------------------------------------------ generic
  static String? required(String? value, [String field = 'This field']) =>
      InputSanitizer.clean(value).isEmpty ? '$field is required' : null;

  // ------------------------------------------------------------------ email
  // local@domain.tld - no spaces, no double dots, a real-looking domain with a TLD of 2+ letters.
  static final RegExp _email = RegExp(
    r"^[a-z0-9!#$%&'*+/=?^_`{|}~-]+(\.[a-z0-9!#$%&'*+/=?^_`{|}~-]+)*"
    r'@([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  );

  static String? email(String? value) {
    final v = InputSanitizer.email(value);
    if (v.isEmpty) return 'Email is required';
    if (v.length > InputLimits.emailMax) return 'Email must be at most ${InputLimits.emailMax} characters';
    final local = v.split('@').first;
    if (!_email.hasMatch(v) || local.length > 64) return 'Enter a valid email';
    return null;
  }

  // ------------------------------------------------------------------ name
  // Letters in any language (+ their combining marks, needed for Urdu/Hindi), spaces,
  // apostrophes, hyphens and dots.
  static final RegExp _nameChars = RegExp(r"^[\p{L}\p{M} '\u2019.\-]+$", unicode: true);

  static String? name(String? value) {
    final v = InputSanitizer.clean(value);
    if (v.isEmpty) return 'Name is required';
    if (v.length < InputLimits.nameMin || v.length > InputLimits.nameMax) {
      return 'Name must be ${InputLimits.nameMin}-${InputLimits.nameMax} characters';
    }
    if (!_nameChars.hasMatch(v)) {
      return "Name can only contain letters, spaces, ' - and .";
    }
    if (InputSanitizer.letterCount(v) < InputLimits.nameMinLetters) {
      return 'Name must contain at least ${InputLimits.nameMinLetters} letters';
    }
    return null;
  }

  // ------------------------------------------------------------------ password
  // Supabase Auth "Letters and digits" checks ASCII letters and digits.
  static final RegExp _asciiLetter = RegExp('[A-Za-z]');
  static final RegExp _digit = RegExp('[0-9]');

  static bool hasMinLength(String p) => p.length >= InputLimits.passwordMin;
  static bool hasLetter(String p) => _asciiLetter.hasMatch(p);
  static bool hasDigit(String p) => _digit.hasMatch(p);

  /// Too long for bcrypt (72 bytes). Non-English characters use 2-4 bytes each.
  static bool isTooLong(String p) =>
      p.length > InputLimits.passwordMax || utf8.encode(p).length > InputLimits.passwordMax;

  /// REGISTER: 8-72, a letter and a number, not the same as the email.
  /// The password is never trimmed or sanitized.
  static String? newPassword(String? value, {String? email}) {
    final p = value ?? '';
    if (p.isEmpty) return 'Password is required';
    if (!hasMinLength(p)) return 'Password must be at least ${InputLimits.passwordMin} characters';
    if (isTooLong(p)) return 'Password must be at most ${InputLimits.passwordMax} characters';
    if (!hasLetter(p) || !hasDigit(p)) return 'Password must contain a letter and a number';
    final e = InputSanitizer.email(email);
    if (e.isNotEmpty && p.trim().toLowerCase() == e) return 'Password cannot be the same as your email';
    return null;
  }

  /// LOGIN: only required, so existing users with older (e.g. 6-character) passwords can log in.
  static String? loginPassword(String? value) => (value == null || value.isEmpty) ? 'Password is required' : null;

  static String? confirmPassword(String? value, String password) {
    if (value == null || value.isEmpty) return 'Please confirm your password';
    if (value != password) return 'Passwords do not match';
    return null;
  }

  // ------------------------------------------------------------------ search / check / comment / chat
  static String? search(String? value) {
    final v = InputSanitizer.clean(value);
    if (v.length < InputLimits.searchMin || !InputSanitizer.hasLetterOrDigit(v)) {
      return 'Type at least ${InputLimits.searchMin} characters';
    }
    if (v.length > InputLimits.searchMax) return 'Search must be at most ${InputLimits.searchMax} characters';
    return null;
  }

  static String? checkText(String? value) {
    final v = InputSanitizer.clean(value);
    if (v.isEmpty) return AppStrings.checkEmpty;
    if (v.length < InputLimits.checkTextMin) {
      return 'Text is too short. Write at least ${InputLimits.checkTextMin} characters.';
    }
    if (v.length > InputLimits.checkTextMax) {
      return 'Text is too long. Use at most ${InputLimits.checkTextMax} characters.';
    }
    if (InputSanitizer.letterCount(v) < InputLimits.checkTextMinLetters) {
      return 'Text must contain real words, not only numbers or symbols.';
    }
    return null;
  }

  static String? comment(String? value) => _limited(value, 'Comment', InputLimits.commentMin, InputLimits.commentMax);

  static String? chatMessage(String? value) =>
      _limited(value, 'Message', InputLimits.chatMessageMin, InputLimits.chatMessageMax);

  static String? _limited(String? value, String field, int min, int max) {
    final v = InputSanitizer.clean(value);
    if (v.isEmpty || !InputSanitizer.hasLetterOrDigit(v)) return '$field cannot be empty';
    if (v.length < min || v.length > max) return '$field must be $min-$max characters';
    return null;
  }
}
