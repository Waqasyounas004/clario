import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';

enum ViewState { idle, busy, error }

/// Shared loading / error handling for every ViewModel.
abstract class BaseViewModel extends ChangeNotifier {
  ViewState _state = ViewState.idle;
  AppError? _error;
  bool _disposed = false;

  ViewState get state => _state;
  bool get isBusy => _state == ViewState.busy;
  bool get hasError => _state == ViewState.error;

  /// The last error (null when the last action worked). Its message is safe to show.
  AppError? get error => _error;
  String? get errorMessage => _error?.message;

  void setState(ViewState state, {AppError? error}) {
    _state = state;
    _error = error;
    notifyListeners();
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    if (_state == ViewState.error) _state = ViewState.idle;
    notifyListeners();
  }

  /// Runs [action] with busy/error state handled. Every exception goes through [ErrorMapper]
  /// (an expired session is reported, so the app opens Login).
  /// Returns the result, or null if it failed. A silent error (e.g. cancelled) leaves no error.
  Future<T?> runSafe<T>(Future<T> Function() action) async {
    setState(ViewState.busy);
    try {
      final result = await action();
      setState(ViewState.idle);
      return result;
    } catch (e, st) {
      final error = ErrorMapper.handle(e, st);
      setState(error.silent ? ViewState.idle : ViewState.error, error: error.silent ? null : error);
    }
    return null;
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
