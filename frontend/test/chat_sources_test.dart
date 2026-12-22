import 'package:calrio_app/core/routes/route_generator.dart';
import 'package:calrio_app/data/models/chat_message.dart';
import 'package:calrio_app/data/models/news_article.dart';
import 'package:calrio_app/data/models/news_explanation.dart';
import 'package:calrio_app/data/repositories/news_repository.dart';
import 'package:calrio_app/viewmodels/chat_viewmodel.dart';
import 'package:calrio_app/views/screens/chat/chat_screen.dart';
import 'package:calrio_app/views/screens/news/news_detail_screen.dart';
import 'package:calrio_app/views/widgets/analysis_result_tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const sourceTitle = 'Leaders agree on new climate deal at summit';

/// Answers with one cited news source, like the chat function does for news questions.
class SourcesApi implements ChatApi {
  @override
  Future<ChatReply> chat(List<ChatMessage> messages, {ChatArticle? article}) async => ChatReply(
        reply: 'World leaders agreed on a climate deal [1].',
        remainingToday: 39,
        sources: [
          ChatSource(
            title: sourceTitle,
            source: 'Example News',
            url: 'https://example.com/climate-deal',
            publishedAt: DateTime.now().subtract(const Duration(hours: 3)),
            description: 'The agreement sets new targets for 2035.',
            index: 1,
          ),
        ],
      );
}

/// Records the article it was asked to analyse and adds a fake news result.
class FakeAnalyzer implements ArticleAnalyzer {
  NewsArticle? analyzed;

  @override
  Future<NewsArticle> analyze(NewsArticle article) async {
    analyzed = article;
    return article.withAnalysis(fakeNews: const FakeNewsResult(label: 'Real', confidence: 0.91));
  }
}

/// The detail screen's "AI summary" card loads at once (Step 8), so explain() answers here.
class StubNewsRepository implements NewsRepository {
  @override
  Future<NewsExplanation> explain(NewsArticle article, ExplainLevel level) async => NewsExplanation(
        level: level,
        tldr: 'Leaders agreed on a climate deal.',
        summary: 'Leaders agreed on new climate targets.',
        keyPoints: const [],
        hardWords: const [],
        whyItMatters: '',
        basedOnFullArticle: true,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('source cards render under the answer and open the news detail screen with analysis',
      (tester) async {
    final store = ChatStore(SourcesApi());
    final analyzer = FakeAnalyzer();
    final repo = StubNewsRepository();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ChatStore>.value(value: store),
        Provider<ArticleAnalyzer>.value(value: analyzer),
        Provider<NewsRepository>.value(value: repo),
      ],
      child: const MaterialApp(home: ChatScreen.general(), onGenerateRoute: RouteGenerator.generate),
    ));

    await tester.tap(find.text("What's happening in the world today?"));
    await tester.pumpAndSettle();

    // card: title, source + time ago, citation number
    expect(find.text('Sources'), findsOneWidget);
    expect(find.text(sourceTitle), findsOneWidget);
    expect(find.textContaining('Example News'), findsOneWidget);
    expect(find.textContaining('ago'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Source: $sourceTitle')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat-source-https://example.com/climate-deal')));
    await tester.pumpAndSettle();

    expect(find.byType(NewsDetailScreen), findsOneWidget);
    expect(analyzer.analyzed?.url, 'https://example.com/climate-deal'); // analysis was requested
    expect(find.byType(FakeNewsTile), findsOneWidget); // and is shown
    expect(find.text('Leaders agreed on a climate deal.'), findsOneWidget); // AI summary loaded by itself
  });
}
