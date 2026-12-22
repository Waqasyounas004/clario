import '../../core/errors/app_error.dart';
import 'news_article.dart';

enum ChatRole { user, assistant }

enum ChatStatus { sending, sent, failed }

/// One message in a chat. Kept in memory only (never stored in the database).
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.status = ChatStatus.sent,
    this.error,
    this.sources = const [],
  });

  final String id;
  final ChatRole role;
  final String text;
  final DateTime createdAt;
  final ChatStatus status;

  /// Why sending failed (only when [status] is failed). Its message is safe to show.
  final AppError? error;

  /// News articles the assistant's answer is based on (general chat, news questions).
  final List<ChatSource> sources;

  bool get isUser => role == ChatRole.user;

  ChatMessage copyWith({ChatStatus? status, AppError? error}) => ChatMessage(
        id: id,
        role: role,
        text: text,
        createdAt: createdAt,
        status: status ?? this.status,
        error: error,
        sources: sources,
      );

  /// Shape the chat Edge Function expects.
  Map<String, dynamic> toJson({int? maxChars}) => {
        'role': role == ChatRole.user ? 'user' : 'assistant',
        'content': maxChars != null && text.length > maxChars ? text.substring(0, maxChars).trim() : text,
      };
}

/// The article a chat is about (sent as context with every message).
class ChatArticle {
  const ChatArticle({required this.title, this.description, this.url});

  final String title;
  final String? description;
  final String? url;

  /// Within the chat function's limits (title 3-500, description <= 3000, url <= 2000, http(s) only).
  Map<String, dynamic> toJson() {
    String cut(String s, int max) => s.length > max ? s.substring(0, max).trim() : s;
    final d = description?.trim();
    final u = url?.trim();
    return {
      'title': cut(title.trim(), 500),
      if (d != null && d.isNotEmpty) 'description': cut(d, 3000),
      if (u != null && u.length <= 2000 && (u.startsWith('http://') || u.startsWith('https://'))) 'url': u,
    };
  }

  /// Same article = same conversation.
  String get key => (url != null && url!.isNotEmpty) ? url! : title;
}

/// A news article the assistant used (from the chat function's `sources`).
class ChatSource {
  const ChatSource({
    required this.title,
    required this.source,
    required this.url,
    this.publishedAt,
    this.description,
    this.image,
    this.index,
  });

  final String title;
  final String source;
  final String url;
  final DateTime? publishedAt;
  final String? description;
  final String? image;

  /// The number the answer cites it with, e.g. [1].
  final int? index;

  /// Null when the item is not usable (no title or no http(s) link).
  static ChatSource? fromJson(Object? json) {
    if (json is! Map) return null;
    final title = json['title'];
    final url = json['url'];
    if (title is! String || title.trim().isEmpty || url is! String || !url.startsWith('http')) return null;
    final src = json['source'];
    return ChatSource(
      title: title.trim(),
      source: src is String && src.trim().isNotEmpty ? src.trim() : 'Unknown source',
      url: url,
      publishedAt: DateTime.tryParse(json['published_at']?.toString() ?? '')?.toLocal(),
      description: json['description'] is String ? json['description'] as String : null,
      image: json['image'] is String ? json['image'] as String : null,
      index: json['index'] is int ? json['index'] as int : null,
    );
  }

  /// Opens in the normal news detail screen (the AI analysis is loaded there).
  NewsArticle toNewsArticle() => NewsArticle(
        id: url,
        title: title,
        description: description,
        url: url,
        image: image,
        publishedAt: publishedAt,
        sourceName: source,
        provider: 'gnews',
      );
}

/// The chat function's answer.
class ChatReply {
  const ChatReply({required this.reply, this.remainingToday, this.sources = const []});

  final String reply;
  final int? remainingToday;
  final List<ChatSource> sources;
}

/// What the chat ViewModel needs (lets tests use a fake).
abstract class ChatApi {
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article});
}
