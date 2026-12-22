/// Relative API paths. The base URL comes from [EnvConfig.apiBaseUrl].
class ApiEndpoints {
  ApiEndpoints._();

  static const String health = '/health';

  // Clario FastAPI backend (backend/app/routes)
  static const String news = '/news'; // GET  latest news + analysis
  static const String classify = '/classify'; // POST fake news check
  static const String clickbait = '/clickbait'; // POST clickbait check
  static const String category = '/category'; // POST news category
  static const String explain = '/explain'; // POST AI explanation (beginner / intermediate / expert)

  // Auth
  static const String register = '/auth/register';
  static const String login = '/auth/login';
  static const String me = '/auth/me';
}
