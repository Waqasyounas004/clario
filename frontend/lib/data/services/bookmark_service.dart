import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../models/bookmark.dart';

/// Saved articles. An interface, so widget tests can use a fake.
abstract class BookmarkApi {
  Future<List<Bookmark>> list();
  Future<void> add(Bookmark bookmark);
  Future<void> remove(String url);
}

/// public.bookmarks (RLS: select / insert / delete own rows only).
class BookmarkService implements BookmarkApi {
  BookmarkService(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Bookmark>> list() async {
    final rows = await _client
        .from('bookmarks')
        .select('article_url, title, image, source, saved_at')
        .order('saved_at', ascending: false)
        .limit(500);
    return rows.map(Bookmark.fromJson).toList();
  }

  @override
  Future<void> add(Bookmark bookmark) async {
    // Saving the same article twice is not an error (unique user_id + article_url).
    await _client
        .from('bookmarks')
        .upsert(bookmark.toInsert(), onConflict: 'user_id,article_url', ignoreDuplicates: true);
  }

  @override
  Future<void> remove(String url) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    await _client.from('bookmarks').delete().eq('user_id', uid).eq('article_url', url);
  }
}
