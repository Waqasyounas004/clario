import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../core/utils/input_sanitizer.dart';
import '../core/utils/validators.dart';
import '../data/models/comment.dart';

/// Comments of ONE article: newest first, 20 per page, live updates, post / delete / report.
class CommentsViewModel extends ChangeNotifier {
  CommentsViewModel(this._api, this.articleUrl, {Duration? liveDelay})
      : liveDelay = liveDelay ?? const Duration(seconds: 3);

  final CommentApi _api;
  final String articleUrl;

  /// A new comment from someone else is shown after moderation had time to run
  /// (flagged ones are then invisible because of RLS, so they never appear).
  final Duration liveDelay;

  static const int pageSize = 20;

  final List<Comment> _comments = [];
  final Map<String, CommentAuthor> _authors = {};
  final Set<int> _reported = {};
  int _total = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  bool _posting = false;
  AppError? _loadError;
  void Function()? _stopListening;
  bool _disposed = false;

  List<Comment> get comments => List.unmodifiable(_comments.map((c) => c.withAuthor(_authors[c.userId])));
  int get total => _total;
  bool get hasMore => _hasMore;
  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;
  bool get isPosting => _posting;
  AppError? get loadError => _loadError;
  bool isOwn(Comment c) => c.userId == _api.currentUserId;
  bool isReported(Comment c) => _reported.contains(c.id);

  Future<void> load() async {
    _loading = true;
    _loadError = null;
    _notify();
    try {
      final page = await _api.fetch(articleUrl, limit: pageSize);
      _comments
        ..clear()
        ..addAll(page.comments);
      _hasMore = page.hasMore;
      _total = page.total ?? page.comments.length;
      await _loadAuthors(page.comments);
      _stopListening ??= _api.listen(articleUrl, _onLiveInsert);
    } catch (e, st) {
      _loadError = ErrorMapper.handle(e, st);
    } finally {
      _loading = false;
      _notify();
    }
  }

  /// "Show more". Returns the error to show (null = ok).
  Future<AppError?> loadMore() async {
    if (_loadingMore || !_hasMore || _comments.isEmpty) return null;
    _loadingMore = true;
    _notify();
    try {
      final page = await _api.fetch(articleUrl, before: _comments.last, limit: pageSize);
      final known = _comments.map((c) => c.id).toSet();
      _comments.addAll(page.comments.where((c) => !known.contains(c.id)));
      _hasMore = page.hasMore;
      await _loadAuthors(page.comments);
      return null;
    } catch (e, st) {
      return ErrorMapper.handle(e, st);
    } finally {
      _loadingMore = false;
      _notify();
    }
  }

  /// Validation text for the input box (null = ok).
  static String? validate(String text) => Validators.comment(InputSanitizer.clean(text));

  /// Posts [text]. Returns the error to show (null = posted).
  Future<AppError?> post(String text) async {
    if (_posting) return null;
    final clean = InputSanitizer.clean(text);
    final invalid = Validators.comment(clean);
    if (invalid != null) return AppError(invalid, kind: ErrorKind.validation);
    _posting = true;
    _notify();
    try {
      final c = await _api.post(articleUrl, clean);
      _comments.insert(0, c);
      _total++;
      await _loadAuthors([c]);
      return null;
    } catch (e, st) {
      return ErrorMapper.handle(e, st);
    } finally {
      _posting = false;
      _notify();
    }
  }

  Future<AppError?> delete(Comment c) async {
    try {
      await _api.delete(c.id);
      if (_comments.any((x) => x.id == c.id)) {
        _comments.removeWhere((x) => x.id == c.id);
        _total = (_total - 1).clamp(0, 1 << 30);
      }
      _notify();
      return null;
    } catch (e, st) {
      return ErrorMapper.handle(e, st);
    }
  }

  Future<AppError?> report(Comment c) async {
    try {
      await _api.report(c.id);
      _reported.add(c.id);
      _notify();
      return null;
    } catch (e, st) {
      return ErrorMapper.handle(e, st);
    }
  }

  void _onLiveInsert(int id) {
    Future<void>.delayed(liveDelay, () async {
      if (_disposed || _comments.any((c) => c.id == id)) return;
      try {
        final c = await _api.fetchOne(id); // null = flagged by moderation (RLS) or deleted
        if (c == null || c.isHidden || _disposed || _comments.any((x) => x.id == id)) return;
        _comments.insert(0, c);
        _comments.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        _total++;
        await _loadAuthors([c]);
        _notify();
      } catch (_) {
        // Live updates are a bonus: a failure here is not shown.
      }
    });
  }

  Future<void> _loadAuthors(List<Comment> list) async {
    final missing = list.map((c) => c.userId).where((id) => !_authors.containsKey(id)).toSet();
    if (missing.isEmpty) return;
    try {
      _authors.addAll(await _api.authors(missing));
    } catch (_) {
      // Names are optional; the comment is still shown ("Clario reader").
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopListening?.call();
    super.dispose();
  }
}
