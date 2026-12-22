/// Cleans user text before it is validated or sent anywhere.
///
/// The same rules are used in FastAPI (`backend/app/core/text.py`) and the Edge Functions
/// (`supabase/functions/_shared/http.ts`).
///
/// NEVER use this on passwords - a password must be sent exactly as typed.
class InputSanitizer {
  InputSanitizer._();

  /// Zero-width characters, soft hyphen, word joiner, BOM and bidirectional control marks.
  /// They are invisible and can be used to fake text or hide content.
  static final RegExp _invisible = RegExp(
    r'[\u00AD\u180E\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF]',
  );

  /// Control characters (C0 + DEL + C1). Tabs and new lines become spaces.
  static final RegExp _control = RegExp(r'[\u0000-\u001F\u007F-\u009F]');

  static final RegExp _spaces = RegExp(r'\s+');

  /// Trim, remove control and zero-width characters, and collapse repeated whitespace.
  static String clean(String? input) {
    if (input == null) return '';
    return input.replaceAll(_invisible, '').replaceAll(_control, ' ').replaceAll(_spaces, ' ').trim();
  }

  /// Email: [clean] + lowercase (emails are not case-sensitive for login).
  static String email(String? input) => clean(input).toLowerCase();

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);
  static final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// Number of letters in any language (Urdu, Arabic, Chinese ... count too).
  static int letterCount(String text) => _letter.allMatches(text).length;

  /// True when the text has at least one letter or digit (not only spaces / symbols / emoji).
  static bool hasLetterOrDigit(String text) => _letterOrDigit.hasMatch(text);
}
