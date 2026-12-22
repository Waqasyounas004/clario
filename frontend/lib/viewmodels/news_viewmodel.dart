import 'package:flutter/foundation.dart';

import '../core/constants/input_limits.dart';
import '../core/constants/news_countries.dart';
import '../core/errors/app_error.dart';
import '../core/errors/error_mapper.dart';
import '../core/services/storage_service.dart';
import '../core/utils/input_sanitizer.dart';
import '../core/utils/validators.dart';
import '../data/models/news_article.dart';
import '../data/repositories/news_repository.dart';

/// One tab on the news screen.
class NewsTab {
  const NewsTab({required this.id, required this.label, this.category = 'general'});

  final String id;
  final String label;
  final String category; // GNews category sent to GET /news
}

/// Loading state of one tab (or of the search results).
class NewsFeedState {
  List<NewsArticle> articles = const [];
  bool loading = false;
  AppError? error;
  DateTime? loadedAt;

  bool get isEmpty => articles.isEmpty;
}

/// Holds the news of every tab, so switching tabs does not download again.
class NewsViewModel extends ChangeNotifier {
  NewsViewModel(this._repository, this._storage)
      : _country = NewsCountries.byCode(_storage.newsCountry); // restore the saved country

  final NewsRepository _repository;
  final StorageService _storage;

  static const List<NewsTab> tabs = [
    NewsTab(id: 'trending', label: 'Trending'),
    NewsTab(id: 'world', label: 'World', category: 'world'),
    NewsTab(id: 'business', label: 'Business', category: 'business'),
    NewsTab(id: 'technology', label: 'Technology', category: 'technology'),
    NewsTab(id: 'entertainment', label: 'Entertainment', category: 'entertainment'),
    NewsTab(id: 'sports', label: 'Sports', category: 'sports'),
    NewsTab(id: 'science', label: 'Science', category: 'science'),
    NewsTab(id: 'health', label: 'Health', category: 'health'),
  ];

  Map<String, NewsFeedState> _feeds = _emptyFeeds();
  NewsCountry _country;
  NewsFeedState _search = NewsFeedState();
  String _query = '';
  bool _disposed = false;

  NewsFeedState feed(String tabId) => _feeds[tabId]!;
  NewsFeedState get searchResults => _search;
  String get query => _query;
  bool get isSearching => _query.isNotEmpty;

  /// True when the user typed something that is not a valid search (too short, or only
  /// symbols). Results are cleared and the Search tab shows a hint.
  bool get queryTooShort => _query.isNotEmpty && Validators.search(_query) != null;

  /// Country filter for all tabs. Worldwide (no filter) by default.
  NewsCountry get country => _country;

  static Map<String, NewsFeedState> _emptyFeeds() => {for (final t in tabs) t.id: NewsFeedState()};

  /// Called when the user changes the country (the Profile screen saves it in profiles.country).
  void Function(String? code)? onCountryChanged;

  /// Changes the country. All tabs are cleared and reload when shown.
  /// New state objects are used, so a request still running for the old country cannot overwrite them.
  void setCountry(NewsCountry value) {
    if (value.code == _country.code) return;
    _country = value;
    _feeds = _emptyFeeds();
    _notify();
    _storage.saveNewsCountry(value.code); // remembered for the next app start
    onCountryChanged?.call(value.code);
  }

  /// Loads a tab. Skips the download if it is already loaded, unless [force] (pull-to-refresh).
  Future<void> loadTab(NewsTab tab, {bool force = false}) async {
    final state = _feeds[tab.id]!;
    if (state.loading || (!force && state.loadedAt != null)) return;
    await _load(state, () => _repository.getNews(category: tab.category, country: _country.code));
  }

  /// Searches all news for [text]. An empty text clears the search.
  /// The same text again (pull-to-refresh) reuses the current results while loading;
  /// a new text starts from an empty state, so old results are never shown under a new query.
  Future<void> search(String text) async {
    // Sanitized and cut to the limit, so the backend gets exactly what was validated.
    var query = InputSanitizer.clean(text);
    if (query.length > InputLimits.searchMax) query = query.substring(0, InputLimits.searchMax).trim();
    final sameQuery = query == _query;
    _query = query;
    final valid = Validators.search(query) == null;
    if (!sameQuery || !valid) {
      _search = NewsFeedState(); // a request still running for the old text cannot write here
    }
    if (!valid) {
      _notify(); // empty -> search closed; 1 character -> "type at least 2 characters"
      return;
    }
    await _load(_search, () => _repository.getNews(query: query));
  }

  void clearSearch() => search('');

  Future<void> _load(NewsFeedState state, Future<NewsFeed> Function() request) async {
    state
      ..loading = true
      ..error = null;
    _notify();
    try {
      final result = await request();
      state
        ..articles = result.articles
        ..loadedAt = DateTime.now();
    } catch (e, st) {
      state.error = ErrorMapper.handle(e, st);
    } finally {
      state.loading = false;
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
