import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errors/app_error.dart';
import '../../core/errors/error_mapper.dart';
import '../../core/errors/error_messages.dart';
import '../models/user_model.dart';

/// What happened to the login, as the app cares about it.
enum AuthEventType { signedIn, signedOut, sessionExpired, passwordRecovery, other }

class AuthEvent {
  const AuthEvent(this.type, this.user);

  final AuthEventType type;
  final UserModel? user;
}

/// Remote data source for authentication, backed by Supabase Auth.
/// Supabase stores and refreshes the session itself (localStorage on Web,
/// SharedPreferences on Android), so no token handling is needed here.
/// Every failure is thrown as an [AppError] (see [ErrorMapper]).
class AuthService {
  AuthService(this._client);

  final SupabaseClient _client;

  GoTrueClient get _auth => _client.auth;

  /// Where Supabase sends the user back after Google / Facebook sign-in and from the password-reset email.
  /// Web: the page the app runs on (e.g. http://localhost:5000). Android: the deep link.
  static String get redirectUrl => kIsWeb ? Uri.base.origin : androidRedirectUrl;

  /// Must match the intent-filter in AndroidManifest.xml and be listed
  /// under Supabase -> Authentication -> URL Configuration -> Redirect URLs.
  static const String androidRedirectUrl = 'com.calrio.app://login-callback';

  Future<UserModel> login(String email, String password) => _guard(() async {
        final res = await _auth.signInWithPassword(email: email, password: password);
        final user = res.user;
        if (user == null) throw const AppError(ErrorMessages.loginFailed, canRetry: true);
        return UserModel.fromSupabase(user);
      });

  /// Returns the new user, or `null` when Supabase requires the user to
  /// confirm their email before a session is created.
  Future<UserModel?> register({
    required String name,
    required String email,
    required String password,
  }) =>
      _guard(() async {
        final res = await _auth.signUp(
          email: email,
          password: password,
          data: {'name': name},
        );
        final user = res.user;
        if (user == null) throw const AppError(ErrorMessages.signupFailed, canRetry: true);
        // With "Confirm email" enabled, Supabase returns a user but no session.
        if (res.session == null) return null;
        return UserModel.fromSupabase(user);
      });

  /// Opens Google's sign-in page. The result does not come back from this
  /// call: Supabase redirects back to the app, and the new session arrives
  /// through [authEvents]. Closing the Google page is not an error.
  Future<void> signInWithGoogle() => _guard(() async {
        final opened = await _auth.signInWithOAuth(OAuthProvider.google, redirectTo: redirectUrl);
        if (!opened) {
          throw const AppError(ErrorMessages.googleFailed, kind: ErrorKind.auth, canRetry: true);
        }
      });

  /// Same pattern as Google. Facebook asks for the email + public profile (name, picture).
  Future<void> signInWithFacebook() => _guard(() async {
        final opened = await _auth.signInWithOAuth(
          OAuthProvider.facebook,
          redirectTo: redirectUrl,
          scopes: 'email public_profile',
        );
        if (!opened) {
          throw const AppError(ErrorMessages.facebookFailed, kind: ErrorKind.auth, canRetry: true);
        }
      });

  /// Sends the password-reset email. The link opens the app, which then receives
  /// [AuthEventType.passwordRecovery].
  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.resetPasswordForEmail(email, redirectTo: redirectUrl));

  /// Sets a new password for the logged-in user (used after the reset link).
  Future<void> updatePassword(String password) => _guard(() => _auth.updateUser(UserAttributes(password: password)));

  /// Login changes, including returning from Google sign-in or the reset link.
  /// Stream errors (e.g. an error in the redirect URL) arrive as [AppError].
  Stream<AuthEvent> get authEvents => _auth.onAuthStateChange.map((state) {
        final user = state.session?.user;
        final model = user == null ? null : UserModel.fromSupabase(user);
        final type = switch (state.event) {
          AuthChangeEvent.passwordRecovery => AuthEventType.passwordRecovery,
          AuthChangeEvent.signedIn ||
          AuthChangeEvent.initialSession ||
          AuthChangeEvent.userUpdated =>
            AuthEventType.signedIn,
          AuthChangeEvent.signedOut => state.signOutReason == SignOutReason.userInitiated || state.signOutReason == null
              ? AuthEventType.signedOut
              : AuthEventType.sessionExpired,
          _ => AuthEventType.other,
        };
        return AuthEvent(type, model);
      }).handleError(
        (Object e, StackTrace st) => throw ErrorMapper.map(e, st),
      );

  /// The user from the session Supabase restored on start-up, if any.
  UserModel? get currentUser {
    final user = _auth.currentUser;
    return user == null ? null : UserModel.fromSupabase(user);
  }

  /// Access token to send to your own backend (e.g. FastAPI) as a Bearer token.
  String? get accessToken => _auth.currentSession?.accessToken;

  /// Logs out. If the server can't be reached, the session is still removed on this device,
  /// so logging out always works.
  Future<void> logout() async {
    try {
      await _auth.signOut();
    } catch (e, st) {
      ErrorMapper.map(e, st); // debug log only
      await clearLocalSession();
    }
  }

  /// Clears the session on this device only. Used after the account was deleted and when
  /// the session expired, when the server-side sign-out would fail.
  Future<void> clearLocalSession() async {
    try {
      await _auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // nothing else to clean up
    }
  }

  /// Converts Supabase / network errors into [AppError].
  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }
}
