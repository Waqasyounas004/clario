import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/edge_functions_service.dart';

/// Single source of truth for auth, so ViewModels never touch
/// Supabase directly.
class AuthRepository {
  AuthRepository(this._service, this._functions);

  final AuthService _service;
  final EdgeFunctionsService _functions;

  Future<UserModel> login(String email, String password) => _service.login(email, password);

  /// Returns `null` when the user must confirm their email before logging in.
  Future<UserModel?> register({
    required String name,
    required String email,
    required String password,
  }) =>
      _service.register(name: name, email: email, password: password);

  Future<void> signInWithGoogle() => _service.signInWithGoogle();

  Future<void> signInWithFacebook() => _service.signInWithFacebook();

  Stream<AuthEvent> get authEvents => _service.authEvents;

  /// Always completes the same way for existing and unknown emails (only network / limit
  /// errors are thrown), so the app never reveals whether an account exists.
  Future<void> sendPasswordReset(String email) => _service.sendPasswordReset(email);

  Future<void> updatePassword(String password) => _service.updatePassword(password);

  Future<void> clearLocalSession() => _service.clearLocalSession();

  /// Returns the logged-in user if Supabase restored a session, otherwise null.
  Future<UserModel?> restoreSession() async => _service.currentUser;

  Future<void> logout() => _service.logout();

  /// Permanently deletes the logged-in user (delete-account Edge Function), then clears the
  /// session on this device. There is no fallback: if the function is unreachable, nothing is deleted.
  Future<void> deleteAccount() async {
    await _functions.deleteAccount(); // throws AppError (offline / server / session expired)
    await _service.clearLocalSession();
  }
}
