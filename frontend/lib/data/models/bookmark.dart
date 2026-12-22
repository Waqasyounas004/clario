import 'news_article.dart';

/// A saved article (public.bookmarks row: own rows only, RLS).
class Bookmark {
  const Bookmark({required this.url, required this.title, this.image, this.source, this.savedAt});

  final String url;
  final String title;
  final String? image;
  final String? source;
  final DateTime? savedAt;

  bool get hasImage => image != null && image!.startsWith('http');

  factory Bookmark.fromJson(Map<String, dynamic> json) => Bookmark(
        url: json['article_url'] as String? ?? '',
        title: json['title'] as String? ?? '',
        image: json['image'] as String?,
        source: json['source'] as String?,
        savedAt: DateTime.tryParse(json['saved_at']?.toString() ?? '')?.toLocal(),
      );

  factory Bookmark.fromArticle(NewsArticle a) =>
      Bookmark(url: a.url, title: a.title, image: a.image, source: a.sourceName, savedAt: DateTime.now());

  /// Row for INSERT (user_id and saved_at are filled in by the database).
  Map<String, dynamic> toInsert() => {
        'article_url': url,
        'title': title.length > 500 ? title.substring(0, 500) : title,
        if (image != null && image!.length <= 2000) 'image': image,
        if (source != null && source!.length <= 200) 'source': source,
      };

  /// Opens in the detail screen; the 3 models run there because results are not saved.
  NewsArticle toNewsArticle() =>
      NewsArticle(id: url, title: title, url: url, sourceName: source ?? 'Unknown source', provider: '', image: image);
}
