/// Single source of truth for input limits in the app.
///
/// These MUST match the other layers (see AUDIT.md "Step 4 – limits table"):
///   - FastAPI pydantic schemas   (backend/app/schemas, backend/app/routes/news.py)
///   - Edge Functions             (supabase/functions/*)
///   - Database CHECK constraints (supabase/migrations/*)
///   - Supabase Auth settings     (Dashboard: minimum password length / requirements)
class InputLimits {
  InputLimits._();

  // Name (register / profile)            -> profiles.name CHECK 2-50
  static const int nameMin = 2;
  static const int nameMax = 50;
  static const int nameMinLetters = 2;

  // Email (RFC 5321 maximum)
  static const int emailMax = 254;

  // Password. 72 is the bcrypt limit used by Supabase Auth (counted in UTF-8 bytes).
  static const int passwordMin = 8; // Supabase Auth: minimum password length = 8
  static const int passwordMax = 72;

  // News search                           -> FastAPI GET /news q: 2-100
  static const int searchMin = 2;
  static const int searchMax = 100;

  // Check screen text                     -> FastAPI /classify, /clickbait, /category: 10-5000
  static const int checkTextMin = 10;
  static const int checkTextMax = 5000;
  static const int checkTextMinLetters = 3;

  // Comments                              -> comments.body CHECK 1-1000
  static const int commentMin = 1;
  static const int commentMax = 1000;

  // Chat message                          -> Edge Function chat: 1-2000
  static const int chatMessageMin = 1;
  static const int chatMessageMax = 2000;
}
