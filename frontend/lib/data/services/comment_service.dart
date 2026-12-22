import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/comment.dart';

/// Comments in Supabase (RLS: logged-in users read approved + own, insert / delete own;
/// reports: insert own; daily limit + moderation in the database / moderate-comment function).
class CommentService implements CommentApi {
  CommentService(this._client);

  final SupabaseClient _client;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  Future<CommentPage> fetch(String articleUrl, {Comment? before, int limit = 20}) async {
    var query = _client.from('comments').select(Comment.columns).eq('article_url', articleUrl);
    if (before != null) {
      // Older than the last one shown (id breaks ties between equal times).
      final t = before.createdAt.toUtc().toIso8601String();
      query = query.or('created_at.lt.$t,and(created_at.eq.$t,id.lt.${before.id})');
    }
    final rows = await query.order('created_at', ascending: false).order('id', ascending: false).limit(limit + 1);
    final list = rows.map(Comment.fromJson).toList();
    int? total;
    if (before == null) {
      // Count via the id column only: a bare count() means "select *", which includes moderation_reason
      // (hidden from users by a column grant) and is refused with 42501.
      final res =
          await _client.from('comments').select('id').eq('article_url', articleUrl).limit(1).count(CountOption.exact);
      total = res.count;
    }
    return CommentPage(
      comments: list.take(limit).toList(),
      hasMore: list.length > limit,
      total: total,
    );
  }

  @override
  Future<Comment> post(String articleUrl, String body) async {
    final row = await _client
        .from('comments')
        .insert({'article_url': articleUrl, 'body': body})
        .select(Comment.columns)
        .single();
    return Comment.fromJson(row);
  }

  @override
  Future<void> delete(int commentId) => _client.from('comments').delete().eq('id', commentId);

  @override
  Future<void> report(int commentId) async {
    try {
      await _client.from('comment_reports').insert({'comment_id': commentId});
    } on PostgrestException catch (e) {
      if (e.code == '23505') return; // already reported by this user
      rethrow;
    }
  }

  @override
  Future<Map<String, CommentAuthor>> authors(Iterable<String> userIds) async {
    final ids = userIds.toSet().toList();
    if (ids.isEmpty) return {};
    final rows = await _client.rpc('get_comment_authors', params: {'p_user_ids': ids}) as List;
    return {
      for (final r in rows.whereType<Map<String, dynamic>>()) r['id'].toString(): CommentAuthor.fromJson(r),
    };
  }

  @override
  void Function() listen(String articleUrl, void Function(int commentId) onInsert) {
    final channel = _client
        .channel('comments:${articleUrl.hashCode}:${DateTime.now().microsecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'comments',
          filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'article_url', value: articleUrl),
          callback: (payload) {
            final id = payload.newRecord['id'];
            final userId = payload.newRecord['user_id']?.toString();
            if (id is num && userId != currentUserId) onInsert(id.toInt());
          },
        )
        .subscribe();
    return () => _client.removeChannel(channel);
  }

  @override
  Future<Comment?> fetchOne(int commentId) async {
    final row = await _client.from('comments').select(Comment.columns).eq('id', commentId).maybeSingle();
    return row == null ? null : Comment.fromJson(row);
  }
}
