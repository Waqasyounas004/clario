import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../data/models/news_article.dart';
import '../data/models/news_explanation.dart';
import '../data/repositories/news_repository.dart';
import '../data/services/profile_service.dart';

/// AI summary of ONE article (created by the detail screen).
/// [start] loads it automatically at the user's preferred level; each level is downloaded once,
/// so switching back to a level shows it instantly. The level the user picks is remembered.
class ExplainViewModel extends ChangeNotifier {
  ExplainViewModel(this._repository, this.article, {LevelPreference? preference}) : _preference = preference;

  final NewsRepository _repository;
  final NewsArticle article;
  final LevelPreference? _preference;

  ExplainLevel? _selected; // null = not started yet
  bool _starting = false; // reading the preferred level
  final Map<ExplainLevel, NewsExplanation> _results = {};
  final Set<ExplainLevel> _loading = {};
  final Map<ExplainLevel, AppError> _errors = {};
  bool _disposed = false;
  int _failures = 0;

  ExplainLevel? get selected => _selected;
  NewsExplanation? get current => _selected == null ? null : _results[_selected];
  bool get isLoading => _starting || (_selected != null && _loading.contains(_selected));

  /// Goes up by one on every failed request, so the screen shows one snackbar per failure.
  int get failures => _failures;
  AppError? get error => _selected == null ? null : _errors[_selected];

  /// Opens the summary at the saved level (beginner if unknown). Does nothing if the user
  /// already picked a level.
  Future<void> start() async {
    if (_selected != null || _starting) return;
    _starting = true;
    _notify();
    var level = ExplainLevel.beginner;
    try {
      if (_preference != null) level = await _preference.load();
    } catch (e) {
      debugPrint('[ExplainViewModel] preferred level not loaded (${e.runtimeType}) - using beginner');
    }
    _starting = false;
    if (_disposed || _selected != null) return; // the user was faster
    await select(level, remember: false);
  }

  /// Show [level]; downloads it if it is not loaded yet. A level the user picks ([remember])
  /// becomes their preferred level.
  Future<void> select(ExplainLevel level, {bool remember = true}) async {
    final changed = level != _selected;
    _selected = level;
    _notify();
    if (remember && changed) _savePreference(level);
    if (_results.containsKey(level) || _loading.contains(level)) return;
    await _load(level);
  }

  void _savePreference(ExplainLevel level) {
    final pref = _preference;
    if (pref == null) return;
    // Not important enough to bother the user if it fails.
    pref.save(level).catchError((Object e) => debugPrint('[ExplainViewModel] level not saved (${e.runtimeType})'));
  }

  Future<void> retry() async {
    final level = _selected;
    if (level != null && !_loading.contains(level)) await _load(level);
  }

  Future<void> _load(ExplainLevel level) async {
    _loading.add(level);
    _errors.remove(level);
    _notify();
    try {
      _results[level] = await _repository.explain(article, level);
    } catch (e, st) {
      _errors[level] = ErrorMapper.handle(e, st);
      _failures++;
    } finally {
      _loading.remove(level);
      _notify();
    }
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
