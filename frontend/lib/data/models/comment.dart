/// One comment on an article (table public.comments, RLS: approved ones + your own).
class Comment {
  const Comment({
    required this.id,
    required this.userId,
    required this.articleUrl,
    required this.body,
    required this.status,
    required this.createdAt,
    this.authorName,
    this.authorAvatar,
  });

  final int id;
  final String userId;
  final String articleUrl;
  final String body;

  /// approved / pending / flagged / rejected. Others only ever see approved ones.
  final String status;
  final DateTime createdAt;
  final String? authorName;
  final String? authorAvatar;

  /// Hidden from others by moderation (the author still sees it, with a note).
  bool get isHidden => status == 'flagged' || status == 'rejected';

  /// Columns users may read (moderation_reason is service role only).
  static const String columns = 'id, user_id, article_url, body, status, created_at';

  factory Comment.fromJson(Map<String, dynamic> json) => Comment(
        id: (json['id'] as num).toInt(),
        userId: json['user_id'].toString(),
        articleUrl: json['article_url'].toString(),
        body: (json['body'] ?? '').toString(),
        status: (json['status'] ?? 'approved').toString(),
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ?? DateTime.now(),
      );

  Comment withAuthor(CommentAuthor? a) => a == null
      ? this
      : Comment(
          id: id,
          userId: userId,
          articleUrl: articleUrl,
          body: body,
          status: status,
          createdAt: createdAt,
          authorName: a.name,
          authorAvatar: a.avatarUrl,
        );
}

/// Public part of a profile (from get_comment_authors: id, name, avatar_url only).
class CommentAuthor {
  const CommentAuthor({required this.id, this.name, this.avatarUrl});

  final String id;
  final String? name;
  final String? avatarUrl;

  factory CommentAuthor.fromJson(Map<String, dynamic> json) => CommentAuthor(
        id: json['id'].toString(),
        name: (json['name'] as String?)?.trim().isEmpty ?? true ? null : (json['name'] as String).trim(),
        avatarUrl: json['avatar_url'] as String?,
      );
}

/// One page of comments, newest first.
class CommentPage {
  const CommentPage({required this.comments, required this.hasMore, this.total});

  final List<Comment> comments;
  final bool hasMore;

  /// Comments the user can see on this article (only on the first page).
  final int? total;
}

/// What the comments ViewModel needs (lets widget tests use a fake).
abstract class CommentApi {
  String? get currentUserId;

  /// Newest first; [before] = the oldest comment already shown.
  Future<CommentPage> fetch(String articleUrl, {Comment? before, int limit = 20});
  Future<Comment> post(String articleUrl, String body);
  Future<void> delete(int commentId);

  /// One report per user per comment; reporting again is not an error.
  Future<void> report(int commentId);
  Future<Map<String, CommentAuthor>> authors(Iterable<String> userIds);

  /// New comments by other users (Realtime). Returns a function that stops listening.
  void Function() listen(String articleUrl, void Function(int commentId) onInsert);
  Future<Comment?> fetchOne(int commentId);
}
