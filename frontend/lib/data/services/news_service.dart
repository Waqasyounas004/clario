import '../../core/constants/api_endpoints.dart';
import '../../core/network/api_client.dart';
import '../models/news_article.dart';
import '../models/news_explanation.dart';

/// Remote data source for news (Clario FastAPI backend).
/// Every call sends the Supabase access token (auth: true): required by FastAPI in production
/// (REQUIRE_AUTH), ignored in local development.
class NewsService {
  NewsService(this._api);

  final ApiClient _api;

  /// GET /news
  /// [category]: general, world, nation, business, technology, entertainment,
  ///             sports, science, health
  /// [country]:  e.g. "pk" (optional, worldwide when null)
  /// [query]:    search words (optional; without it you get top / trending headlines)
  Future<NewsFeed> fetchNews({
    String category = 'general',
    String? country,
    String? query,
    int max = 10,
  }) async {
    final data = await _api.get(ApiEndpoints.news,
        query: {
          'category': category,
          'max': '$max',
          if (country != null && country.isNotEmpty) 'country': country,
          if (query != null && query.trim().length >= 2) 'q': query.trim(),
        },
        auth: true);
    return NewsFeed.fromJson(data as Map<String, dynamic>);
  }

  /// POST /explain - AI explanation of [article] for the chosen [level].
  /// The backend reads the full article from its URL when it can.
  Future<NewsExplanation> explain(NewsArticle article, ExplainLevel level) async {
    final data = await _api.post(ApiEndpoints.explain,
        body: {
          'title': article.title,
          if (article.description != null) 'description': article.description,
          if (article.content != null) 'content': article.content,
          if (article.url.isNotEmpty) 'url': article.url,
          'level': level.apiValue,
        },
        auth: true);
    return NewsExplanation.fromJson(data as Map<String, dynamic>);
  }

  /// The 3 models for one article, the same way GET /news does it: fake news and category read
  /// "title. description", clickbait reads the headline. A model that fails is left out.
  Future<NewsArticle> analyze(NewsArticle article) async {
    final text = [article.title, article.description]
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .join('. ');
    Future<Map<String, dynamic>?> run(String path, String body) async {
      try {
        return await _api.post(path, body: {'text': body}, auth: true) as Map<String, dynamic>;
      } catch (_) {
        return null; // e.g. a headline under 10 characters
      }
    }

    final r = await Future.wait([
      run(ApiEndpoints.classify, text),
      run(ApiEndpoints.clickbait, article.title),
      run(ApiEndpoints.category, text),
    ]);
    return article.withAnalysis(
      fakeNews: r[0] == null ? null : FakeNewsResult.fromJson(r[0]!),
      clickbait: r[1] == null ? null : ClickbaitResult.fromJson(r[1]!),
      category: r[2] == null ? null : CategoryResult.fromJson(r[2]!),
    );
  }

  /// Runs the 3 models on any text the user typed (headline and/or short news text).
  /// The 3 requests are sent at the same time.
  Future<TextCheckResult> checkText(String text) async {
    final body = {'text': text};
    final results = await Future.wait([
      _api.post(ApiEndpoints.classify, body: body, auth: true),
      _api.post(ApiEndpoints.clickbait, body: body, auth: true),
      _api.post(ApiEndpoints.category, body: body, auth: true),
    ]);
    return TextCheckResult(
      fakeNews: FakeNewsResult.fromJson(results[0] as Map<String, dynamic>),
      clickbait: ClickbaitResult.fromJson(results[1] as Map<String, dynamic>),
      category: CategoryResult.fromJson(results[2] as Map<String, dynamic>),
    );
  }
}
