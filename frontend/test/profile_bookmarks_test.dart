import 'dart:typed_data';

import 'package:calrio_app/data/models/bookmark.dart';
import 'package:calrio_app/data/models/news_article.dart';
import 'package:calrio_app/data/services/bookmark_service.dart';
import 'package:calrio_app/viewmodels/bookmarks_viewmodel.dart';
import 'package:calrio_app/viewmodels/profile_viewmodel.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBookmarks implements BookmarkApi {
  final rows = <Bookmark>[];
  bool fail = false;

  @override
  Future<List<Bookmark>> list() async => List.of(rows);

  @override
  Future<void> add(Bookmark b) async {
    if (fail) throw Exception('offline');
    rows.add(b);
  }

  @override
  Future<void> remove(String url) async => rows.removeWhere((b) => b.url == url);
}

const _article =
    NewsArticle(id: '1', title: 'Title', url: 'https://example.com/a', sourceName: 'Example', provider: 'gnews');

void main() {
  test('photo type comes from the file bytes: jpg / png / webp only', () {
    expect(AvatarRules.extension(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0])), 'jpg');
    expect(AvatarRules.extension(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])), 'png');
    expect(AvatarRules.extension(Uint8List.fromList('RIFF0000WEBPVP8 '.codeUnits)), 'webp');
    expect(AvatarRules.extension(Uint8List.fromList('GIF89a'.codeUnits)), isNull);
  });

  test('bookmark toggle: saved, removed, and restored after an error', () async {
    final api = _FakeBookmarks();
    final vm = BookmarksViewModel(api)..syncUser('u1');
    await Future<void>.delayed(Duration.zero);
    expect(vm.loaded, isTrue);

    expect(await vm.toggle(_article), isTrue);
    expect(vm.isSaved(_article.url), isTrue);
    expect(api.rows.single.title, 'Title');

    expect(await vm.toggle(_article), isFalse);
    expect(vm.isSaved(_article.url), isFalse);

    api.fail = true;
    await expectLater(vm.toggle(_article), throwsA(anything));
    expect(vm.isSaved(_article.url), isFalse);

    vm.syncUser(null); // logout clears the list
    expect(vm.items, isEmpty);
  });

  test('a saved article opens in the detail screen without model results (they run there)', () {
    final a = const Bookmark(url: 'https://x.y/z', title: 'T', source: 'S').toNewsArticle();
    expect(a.needsAnalysis, isTrue);
    expect(a.sourceName, 'S');
  });
}
