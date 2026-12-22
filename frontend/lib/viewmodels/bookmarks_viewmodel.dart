import 'package:flutter/foundation.dart';

import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../data/models/bookmark.dart';
import '../data/models/news_article.dart';
import '../data/services/bookmark_service.dart';

/// The user's saved articles. Shared by the news cards, the detail screen and the Profile screen,
/// so a bookmark icon changes everywhere at once. Cleared when the user logs out or changes.
class BookmarksViewModel extends ChangeNotifier {
  BookmarksViewModel(this._api);

  final BookmarkApi _api;
  String? _userId;
  List<Bookmark> _items = const [];
  bool _loading = false;
  bool _loaded = false;
  AppError? _error;
  bool _disposed = false;

  List<Bookmark> get items => _items;
  bool get loading => _loading;
  bool get loaded => _loaded;
  AppError? get error => _error;

  bool isSaved(String url) => _items.any((b) => b.url == url);

  /// Called by the provider whenever the logged-in user changes.
  void syncUser(String? userId) {
    if (userId == _userId) return;
    _userId = userId;
    _items = const [];
    _loaded = false;
    _error = null;
    if (userId != null) load();
  }

  Future<void> load() async {
    if (_userId == null) return;
    _loading = true;
    _error = null;
    _notify();
    try {
      _items = await _api.list();
      _loaded = true;
    } catch (e, st) {
      _error = ErrorMapper.handle(e, st);
    }
    _loading = false;
    _notify();
  }

  /// Saves or removes [article]. Returns true = now saved, false = now removed. Throws [AppError]
  /// (the list is restored first).
  Future<bool> toggle(NewsArticle article) async {
    if (isSaved(article.url)) {
      await remove(article.url);
      return false;
    }
    final before = _items;
    _items = [Bookmark.fromArticle(article), ..._items];
    _notify();
    try {
      await _api.add(Bookmark.fromArticle(article));
      return true;
    } catch (e, st) {
      _items = before;
      _notify();
      throw ErrorMapper.handle(e, st);
    }
  }

  /// Removes a saved article (optimistic). Throws [AppError] after restoring the list.
  Future<void> remove(String url) async {
    final before = _items;
    _items = _items.where((b) => b.url != url).toList();
    _notify();
    try {
      await _api.remove(url);
    } catch (e, st) {
      _items = before;
      _notify();
      throw ErrorMapper.handle(e, st);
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
