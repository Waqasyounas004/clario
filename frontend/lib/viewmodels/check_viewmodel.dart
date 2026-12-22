import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../core/utils/input_sanitizer.dart';
import '../core/utils/validators.dart';
import '../data/models/news_article.dart';
import '../data/repositories/news_repository.dart';

/// "Check" tab: the user pastes a headline or news text and the 3 models check it.
class CheckViewModel extends ChangeNotifier {
  CheckViewModel(this._repository);

  final NewsRepository _repository;

  TextCheckResult? _result;
  String? _checkedText;
  bool _loading = false;
  AppError? _error;
  bool _disposed = false;

  TextCheckResult? get result => _result;
  String? get checkedText => _checkedText;
  bool get isLoading => _loading;
  AppError? get error => _error;

  /// Returns an error message for the text field, or null if the text is OK.
  /// Same rules as FastAPI (/classify, /clickbait, /category): 10-5000 characters after
  /// sanitizing, with at least 3 letters (any language).
  static String? validate(String? text) {
    return Validators.checkText(text);
  }

  Future<void> check(String text) async {
    final t = InputSanitizer.clean(text); // what is validated is what is sent
    if (_loading || validate(t) != null) return;
    _loading = true;
    _error = null;
    _notify();
    try {
      _result = await _repository.checkText(t);
      _checkedText = t;
    } catch (e, st) {
      _error = ErrorMapper.handle(e, st);
    } finally {
      _loading = false;
      _notify();
    }
  }

  void clear() {
    _result = null;
    _checkedText = null;
    _error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
