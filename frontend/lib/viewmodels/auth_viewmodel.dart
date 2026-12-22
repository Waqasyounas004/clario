import 'dart:async';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../core/errors/session_events.dart';
import '../data/models/user_model.dart';
import '../data/repositories/auth_repository.dart';
import '../data/services/auth_service.dart';
import 'base_viewmodel.dart';

enum RegisterResult { success, needsEmailConfirmation, failed }

class AuthViewModel extends BaseViewModel {
  AuthViewModel(this._repository) {
    // Keeps [user] in sync with Supabase, e.g. when the app comes back from Google sign-in,
    // from the password-reset link, or when the session expires.
    _authSub = _repository.authEvents.listen(_onAuthEvent, onError: _onAuthStreamError);
    // 401 from FastAPI / Edge Functions anywhere in the app.
    _expiredSub = SessionEvents.expired.listen((e) => _expireSession(e));
  }

  final AuthRepository _repository;
  late final StreamSubscription<AuthEvent> _authSub;
  late final StreamSubscription<AppError> _expiredSub;

  UserModel? _user;
  UserModel? get user => _user;
  bool get isLoggedIn => _user != null;

  /// A message for the Login screen (session expired, a Google sign-in problem ...).
  AppError? _loginNotice;
  AppError? get loginNotice => _loginNotice;

  /// Set when the session expired while the user was inside the app: the app opens Login.
  bool _sessionExpiredPending = false;
  bool get sessionExpiredPending => _sessionExpiredPending;

  /// Set when the user opened the password-reset link: the app opens "Set new password".
  bool _passwordRecoveryPending = false;
  bool get passwordRecoveryPending => _passwordRecoveryPending;

  /// The user is on the "Set new password" screen: do not redirect to Home yet.
  bool _inPasswordRecovery = false;
  bool get inPasswordRecovery => _inPasswordRecovery || _passwordRecoveryPending;

  void _onAuthEvent(AuthEvent event) {
    switch (event.type) {
      case AuthEventType.passwordRecovery:
        _user = event.user;
        _passwordRecoveryPending = true;
        notifyListeners();
      case AuthEventType.sessionExpired:
        _expireSession(ErrorMapper.sessionExpired);
      case AuthEventType.signedIn:
      case AuthEventType.signedOut:
        if (event.user?.id == _user?.id) return;
        _user = event.user;
        if (_user != null) _loginNotice = null;
        notifyListeners();
      case AuthEventType.other:
        break;
    }
  }

  /// Errors on the auth stream: a failed token refresh, an error in the Google / reset-link URL.
  void _onAuthStreamError(Object e, StackTrace st) {
    final error = ErrorMapper.map(e, st);
    if (error.silent) return; // e.g. the user closed the Google page
    if (error.sessionExpired) {
      _expireSession(error);
      return;
    }
    // Offline token refresh: Supabase retries by itself, the user stays logged in.
    if (error.kind == ErrorKind.network && isLoggedIn) return;
    _loginNotice = error;
    notifyListeners();
  }

  Future<void> _expireSession(AppError error) async {
    final wasLoggedIn = _user != null;
    _user = null;
    _loginNotice = error;
    _passwordRecoveryPending = false;
    _inPasswordRecovery = false;
    if (wasLoggedIn) _sessionExpiredPending = true;
    notifyListeners();
    await _repository.clearLocalSession();
  }

  /// Called by the navigator watcher once it has opened the Login screen.
  void consumeSessionExpired() => _sessionExpiredPending = false;

  /// Called once the "Set new password" screen is open.
  void startPasswordRecovery() {
    _passwordRecoveryPending = false;
    _inPasswordRecovery = true;
  }

  void clearLoginNotice() {
    if (_loginNotice == null) return;
    _loginNotice = null;
    notifyListeners();
  }

  Future<bool> restoreSession() async {
    _user = await _repository.restoreSession();
    return isLoggedIn;
  }

  Future<bool> login(String email, String password) async {
    _loginNotice = null;
    final user = await runSafe(() => _repository.login(email.trim(), password));
    if (user == null) return false;
    _user = user;
    notifyListeners();
    return true;
  }

  /// Starts Google sign-in. Returns false if it could not be started.
  /// On success the user arrives later through the auth listener above.
  Future<bool> signInWithGoogle() async {
    _loginNotice = null;
    await runSafe(_repository.signInWithGoogle);
    return !hasError;
  }

  /// Same as Google: returns false if it could not be started; the user arrives through the
  /// auth listener. Cancelling on the Facebook page shows nothing.
  Future<bool> signInWithFacebook() async {
    _loginNotice = null;
    await runSafe(_repository.signInWithFacebook);
    return !hasError;
  }

  Future<RegisterResult> register(String name, String email, String password) async {
    final user = await runSafe<UserModel?>(
      () => _repository.register(name: name.trim(), email: email.trim(), password: password),
    );
    if (hasError) return RegisterResult.failed;
    if (user == null) return RegisterResult.needsEmailConfirmation;
    _user = user;
    notifyListeners();
    return RegisterResult.success;
  }

  /// Sends the reset email. Returns null when the same "if an account exists ..." message
  /// should be shown (always, unless the device is offline or too many requests were sent).
  Future<AppError?> sendPasswordReset(String email) async {
    try {
      await _repository.sendPasswordReset(email);
      return null;
    } catch (e, st) {
      final error = ErrorMapper.map(e, st);
      // Only problems that reveal nothing about the account are shown.
      if (error.kind == ErrorKind.network || error.kind == ErrorKind.limit) return error;
      return null;
    }
  }

  /// Sets the new password after the reset link. Returns true on success.
  Future<bool> updatePassword(String password) async {
    final ok = await runSafe(() async {
      await _repository.updatePassword(password);
      return true;
    });
    if (ok != true) return false;
    _inPasswordRecovery = false;
    notifyListeners();
    return true;
  }

  /// The user changed their name on the Profile screen (already saved).
  void updateName(String name) {
    if (_user == null) return;
    _user = _user!.copyWith(name: name);
    notifyListeners();
  }

  /// Deletes the account. Returns true on success (the user is then logged out).
  Future<bool> deleteAccount() async {
    final ok = await runSafe(() async {
      await _repository.deleteAccount();
      return true;
    });
    if (ok != true) return false;
    _user = null;
    notifyListeners();
    return true;
  }

  /// Always logs out on this device, even when offline.
  Future<void> logout() async {
    await _repository.logout();
    _user = null;
    _loginNotice = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSub.cancel();
    _expiredSub.cancel();
    super.dispose();
  }
}
