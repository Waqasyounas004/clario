/// One news article from GET /news, with the results of the 3 ML models.
class NewsArticle {
  const NewsArticle({
    required this.id,
    required this.title,
    required this.url,
    required this.sourceName,
    required this.provider,
    this.description,
    this.content,
    this.image,
    this.publishedAt,
    this.fakeNews,
    this.clickbait,
    this.category,
  });

  final String id;
  final String title;
  final String? description;
  final String? content;
  final String url;
  final String? image;
  final DateTime? publishedAt;
  final String sourceName;
  final String provider; // gnews or newsapi

  final FakeNewsResult? fakeNews;
  final ClickbaitResult? clickbait;
  final CategoryResult? category;

  bool get hasImage => image != null && image!.startsWith('http');

  /// True when none of the 3 model results are there (e.g. an article from a chat answer).
  bool get needsAnalysis => fakeNews == null && clickbait == null && category == null;

  NewsArticle withAnalysis({FakeNewsResult? fakeNews, ClickbaitResult? clickbait, CategoryResult? category}) =>
      NewsArticle(
        id: id,
        title: title,
        url: url,
        sourceName: sourceName,
        provider: provider,
        description: description,
        content: content,
        image: image,
        publishedAt: publishedAt,
        fakeNews: fakeNews ?? this.fakeNews,
        clickbait: clickbait ?? this.clickbait,
        category: category ?? this.category,
      );

  factory NewsArticle.fromJson(Map<String, dynamic> json) {
    final source = json['source'] as Map<String, dynamic>? ?? const {};
    return NewsArticle(
      id: (json['id'] ?? json['url'] ?? '').toString(),
      title: json['title'] as String? ?? '',
      description: json['description'] as String?,
      content: json['content'] as String?,
      url: json['url'] as String? ?? '',
      image: json['image'] as String?,
      publishedAt: DateTime.tryParse(json['published_at']?.toString() ?? '')?.toLocal(),
      sourceName: source['name'] as String? ?? 'Unknown source',
      provider: json['provider'] as String? ?? '',
      fakeNews: json['analysis'] is Map<String, dynamic>
          ? FakeNewsResult.fromJson(json['analysis'] as Map<String, dynamic>)
          : null,
      clickbait: json['clickbait'] is Map<String, dynamic>
          ? ClickbaitResult.fromJson(json['clickbait'] as Map<String, dynamic>)
          : null,
      category: json['category'] is Map<String, dynamic>
          ? CategoryResult.fromJson(json['category'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// Fake news model: "Real" or "Fake" + confidence (0-1).
/// K4: below [uncertainBelow] the app shows "Uncertain" instead of Real / Fake.
class FakeNewsResult {
  const FakeNewsResult({required this.label, required this.confidence});

  final String label;
  final double confidence;

  static const double uncertainBelow = 0.65;

  bool get isUncertain => confidence < uncertainBelow || label.toLowerCase() == 'uncertain';

  /// Fake only when the model is sure enough (an uncertain result is neither Real nor Fake).
  bool get isFake => !isUncertain && label.toLowerCase() == 'fake';

  /// The label shown in the app: Real, Fake or Uncertain.
  String get displayLabel => isUncertain ? 'Uncertain' : label;

  factory FakeNewsResult.fromJson(Map<String, dynamic> json) => FakeNewsResult(
        label: json['label'] as String? ?? '',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      );
}

/// Clickbait model: "Clickbait" or "Not Clickbait" + confidence (0-1).
class ClickbaitResult {
  const ClickbaitResult({required this.label, required this.confidence});

  final String label;
  final double confidence;

  bool get isClickbait => label.toLowerCase() == 'clickbait';

  factory ClickbaitResult.fromJson(Map<String, dynamic> json) => ClickbaitResult(
        label: json['label'] as String? ?? '',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      );
}

/// Category model: top category (or "general" when unsure) + top 3.
class CategoryResult {
  const CategoryResult({
    required this.category,
    required this.confidence,
    required this.lowConfidence,
    required this.top3,
  });

  final String category;
  final double confidence;
  final bool lowConfidence;
  final List<CategoryScore> top3;

  /// "technology" -> "Technology"
  String get displayName => category.isEmpty ? '' : category[0].toUpperCase() + category.substring(1);

  factory CategoryResult.fromJson(Map<String, dynamic> json) => CategoryResult(
        category: json['category'] as String? ?? 'general',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
        lowConfidence: json['low_confidence'] as bool? ?? false,
        top3: (json['top3'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(CategoryScore.fromJson)
            .toList(),
      );
}

class CategoryScore {
  const CategoryScore({required this.category, required this.confidence});

  final String category;
  final double confidence;

  factory CategoryScore.fromJson(Map<String, dynamic> json) => CategoryScore(
        category: json['category'] as String? ?? '',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      );
}

/// The whole GET /news response.
class NewsFeed {
  const NewsFeed({required this.articles, required this.providersUsed, required this.cached});

  final List<NewsArticle> articles;
  final List<String> providersUsed;
  final bool cached;

  factory NewsFeed.fromJson(Map<String, dynamic> json) => NewsFeed(
        articles: (json['articles'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(NewsArticle.fromJson)
            .where((a) => a.title.isNotEmpty && a.url.isNotEmpty)
            .toList(),
        providersUsed: (json['providers_used'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
        cached: json['cached'] as bool? ?? false,
      );
}

/// Result of checking text the user typed (POST /classify, /clickbait, /category).
class TextCheckResult {
  const TextCheckResult({required this.fakeNews, required this.clickbait, required this.category});

  final FakeNewsResult fakeNews;
  final ClickbaitResult clickbait;
  final CategoryResult category;
}
