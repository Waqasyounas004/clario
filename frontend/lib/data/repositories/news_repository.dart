import 'package:flutter/foundation.dart';

import '../models/news_article.dart';
import '../models/news_explanation.dart';
import '../services/edge_functions_service.dart';
import '../services/news_service.dart';

/// Adds the fake news / clickbait / category results to an article that has none
/// (lets widget tests use a fake).
abstract class ArticleAnalyzer {
  Future<NewsArticle> analyze(NewsArticle article);
}

class NewsRepository implements ArticleAnalyzer {
  NewsRepository(this._service, this._functions);

  final NewsService _service; // FastAPI
  final EdgeFunctionsService _functions; // Supabase Edge Functions

  Future<NewsFeed> getNews({String category = 'general', String? country, String? query}) =>
      _service.fetchNews(category: category, country: country, query: query);

  /// AI explanation from the `explain-article` Edge Function (logged-in users, shared cache,
  /// daily limit). If the function cannot be reached or fails with a 5xx error, the FastAPI
  /// /explain endpoint is used instead. 401 / 429 / 400 are shown to the user, not retried.
  Future<NewsExplanation> explain(NewsArticle article, ExplainLevel level) async {
    try {
      return await _functions.explainArticle(article, level);
    } on EdgeFunctionUnavailable catch (e) {
      debugPrint('[NewsRepository] explain-article unavailable ($e) - using FastAPI /explain');
      return _service.explain(article, level);
    }
  }

  Future<TextCheckResult> checkText(String text) => _service.checkText(text);

  @override
  Future<NewsArticle> analyze(NewsArticle article) => _service.analyze(article);
}
