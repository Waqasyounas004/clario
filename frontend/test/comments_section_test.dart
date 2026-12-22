import 'package:calrio_app/core/constants/app_strings.dart';
import 'package:calrio_app/core/errors/error_mapper.dart';
import 'package:calrio_app/core/errors/error_messages.dart';
import 'package:calrio_app/data/models/comment.dart';
import 'package:calrio_app/views/screens/news/widgets/comments_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

const me = 'user-me';
const other = 'user-other';
const url = 'https://example.com/a';

Comment comment(int id, String user, String body, {String status = 'approved', int minutesAgo = 0}) => Comment(
      id: id,
      userId: user,
      articleUrl: url,
      body: body,
      status: status,
      createdAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
    );

/// In-memory comments with the same rules as the database (newest first, pages, own delete).
class FakeCommentApi implements CommentApi {
  FakeCommentApi(this.rows);

  final List<Comment> rows;
  final List<int> reported = [];
  final List<String> posted = [];
  Object? postError;
  void Function(int)? onInsert;
  int nextId = 1000;

  @override
  String? get currentUserId => me;

  List<Comment> get _sorted => [...rows]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<CommentPage> fetch(String articleUrl, {Comment? before, int limit = 20}) async {
    var list = _sorted;
    if (before != null) list = list.skipWhile((c) => c.id != before.id).skip(1).toList();
    return CommentPage(
        comments: list.take(limit).toList(), hasMore: list.length > limit, total: before == null ? rows.length : null);
  }

  @override
  Future<Comment> post(String articleUrl, String body) async {
    if (postError != null) throw postError!;
    posted.add(body);
    final c = comment(nextId++, me, body);
    rows.add(c);
    return c;
  }

  @override
  Future<void> delete(int commentId) async => rows.removeWhere((c) => c.id == commentId && c.userId == me);

  @override
  Future<void> report(int commentId) async => reported.add(commentId);

  @override
  Future<Map<String, CommentAuthor>> authors(Iterable<String> userIds) async => {
        me: const CommentAuthor(id: me, name: 'Aisha'),
        other: const CommentAuthor(id: other, name: 'Bilal'),
      };

  @override
  void Function() listen(String articleUrl, void Function(int) cb) {
    onInsert = cb;
    return () => onInsert = null;
  }

  @override
  Future<Comment?> fetchOne(int commentId) async {
    final c = rows.where((x) => x.id == commentId).firstOrNull;
    return c == null || c.status != 'approved' ? null : c;
  }
}

Future<void> pumpSection(WidgetTester tester, FakeCommentApi api) async {
  await tester.pumpWidget(Provider<CommentApi>.value(
    value: api,
    child: const MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: CommentsSection(articleUrl: url, liveDelay: Duration.zero))),
    ),
  ));
  await tester.pumpAndSettle();
}

FilledButton postButton(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('comment-post')));

void main() {
  testWidgets('empty state, header count and Post disabled when empty', (tester) async {
    await pumpSection(tester, FakeCommentApi([]));
    expect(find.text('${AppStrings.commentsTitle} (0)'), findsOneWidget);
    expect(find.text(AppStrings.commentsEmpty), findsOneWidget);
    expect(postButton(tester).onPressed, isNull);
    await tester.enterText(find.byKey(const ValueKey('comment-input')), '   ');
    await tester.pump();
    expect(postButton(tester).onPressed, isNull); // spaces only
  });

  testWidgets('post: shown at the top with my name, input cleared, count + 1', (tester) async {
    final api = FakeCommentApi([comment(1, other, 'Older comment', minutesAgo: 5)]);
    await pumpSection(tester, api);
    expect(find.text('${AppStrings.commentsTitle} (1)'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('comment-input')), '  Great   article!  ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('comment-post')));
    await tester.pumpAndSettle();

    expect(api.posted, ['Great article!']); // sanitized
    expect(find.text('${AppStrings.commentsTitle} (2)'), findsOneWidget);
    expect(find.text('Aisha (${AppStrings.commentYou})'), findsOneWidget);
    final bodies = tester.widgetList<Text>(find.textContaining(RegExp('Great article!|Older comment'))).toList();
    expect(bodies.first.data, 'Great article!'); // newest first
    expect(tester.widget<TextField>(find.byKey(const ValueKey('comment-input'))).controller!.text, isEmpty);
  });

  testWidgets('counter appears only from 900 characters', (tester) async {
    await pumpSection(tester, FakeCommentApi([]));
    await tester.enterText(find.byKey(const ValueKey('comment-input')), 'a' * 899);
    await tester.pump();
    expect(find.text('899 / 1000'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('comment-input')), 'a' * 950);
    await tester.pump();
    expect(find.text('950 / 1000'), findsOneWidget);
  });

  testWidgets('delete own comment after confirming; others have Report instead', (tester) async {
    final api = FakeCommentApi([comment(1, me, 'My comment'), comment(2, other, 'Their comment', minutesAgo: 1)]);
    await pumpSection(tester, api);
    expect(find.byTooltip(AppStrings.commentDelete), findsOneWidget); // only on my comment
    expect(find.byTooltip(AppStrings.commentReport), findsOneWidget); // only on theirs

    await tester.tap(find.byTooltip(AppStrings.commentDelete));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.commentDeleteTitle), findsOneWidget);
    await tester.tap(find.text(AppStrings.cancel));
    await tester.pumpAndSettle();
    expect(find.text('My comment'), findsOneWidget); // cancelled: still there

    await tester.tap(find.byTooltip(AppStrings.commentDelete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.commentDelete));
    await tester.pumpAndSettle();
    expect(find.text('My comment'), findsNothing);
    expect(find.text('${AppStrings.commentsTitle} (1)'), findsOneWidget);
    expect(find.text(AppStrings.commentDeleted), findsOneWidget);
  });

  testWidgets('report another user\'s comment after confirming', (tester) async {
    final api = FakeCommentApi([comment(2, other, 'Their comment')]);
    await pumpSection(tester, api);
    await tester.tap(find.byTooltip(AppStrings.commentReport));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.commentReportTitle), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, AppStrings.commentReport));
    await tester.pumpAndSettle();
    expect(api.reported, [2]);
    expect(find.text(AppStrings.commentReportDone), findsOneWidget);
    expect(find.text(AppStrings.commentReported), findsOneWidget);
    expect(find.byTooltip(AppStrings.commentReport), findsNothing); // only once
  });

  testWidgets('my flagged comment shows the "Hidden" note', (tester) async {
    await pumpSection(tester, FakeCommentApi([comment(1, me, 'Buy now!!!', status: 'flagged')]));
    expect(find.text('Buy now!!!'), findsOneWidget);
    expect(find.text(AppStrings.commentHidden), findsOneWidget);
  });

  testWidgets('daily limit (PT429) -> friendly message, text kept', (tester) async {
    final api = FakeCommentApi([])
      ..postError = const PostgrestException(message: ErrorMessages.commentLimit, code: 'PT429');
    await pumpSection(tester, api);
    await tester.enterText(find.byKey(const ValueKey('comment-input')), 'One more');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('comment-post')));
    await tester.pumpAndSettle();
    expect(find.text(ErrorMessages.commentLimit), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('comment-input'))).controller!.text, 'One more');
    expect(ErrorMapper.map(api.postError!).message, ErrorMessages.commentLimit);
  });

  testWidgets('20 at a time with "Show more"', (tester) async {
    final api = FakeCommentApi([for (var i = 1; i <= 25; i++) comment(i, other, 'Comment $i', minutesAgo: i)]);
    await pumpSection(tester, api);
    expect(find.text('${AppStrings.commentsTitle} (25)'), findsOneWidget);
    expect(find.text('Comment 20'), findsOneWidget);
    expect(find.text('Comment 21'), findsNothing);
    await tester.ensureVisible(find.text(AppStrings.commentShowMore));
    await tester.tap(find.text(AppStrings.commentShowMore));
    await tester.pumpAndSettle();
    expect(find.text('Comment 25'), findsOneWidget);
    expect(find.text(AppStrings.commentShowMore), findsNothing);
  });

  testWidgets('live: a new approved comment from someone else appears; a flagged one does not', (tester) async {
    final api = FakeCommentApi([]);
    await pumpSection(tester, api);
    api.rows.add(comment(50, other, 'Hello from Bilal'));
    api.rows.add(comment(51, other, 'Spam spam', status: 'flagged'));
    api.onInsert!(50);
    api.onInsert!(51);
    await tester.pumpAndSettle();
    expect(find.text('Hello from Bilal'), findsOneWidget);
    expect(find.text('Spam spam'), findsNothing);
    expect(find.text('${AppStrings.commentsTitle} (1)'), findsOneWidget);
  });
}
