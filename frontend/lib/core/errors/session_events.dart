import 'dart:async';

import 'app_error.dart';

/// App-wide signal "the login is no longer valid" (401 from a server, expired refresh token).
/// AuthViewModel listens, signs out locally and the app opens the Login screen.
class SessionEvents {
  SessionEvents._();

  static final StreamController<AppError> _expired = StreamController<AppError>.broadcast();

  static Stream<AppError> get expired => _expired.stream;

  static void reportExpired(AppError error) => _expired.add(error);
}
