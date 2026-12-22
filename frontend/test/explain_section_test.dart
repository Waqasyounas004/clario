import 'dart:async';

import 'package:calrio_app/core/constants/app_strings.dart';
import 'package:calrio_app/data/models/news_article.dart';
import 'package:calrio_app/data/models/news_explanation.dart';
import 'package:calrio_app/data/repositories/news_repository.dart';
import 'package:calrio_app/data/services/profile_service.dart';
import 'package:calrio_app/views/screens/news/widgets/explain_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

const article = NewsArticle(
  id: 'https://example.com/reef',
  title: 'Scientists test a new lure to protect the reef',
  url: 'https://example.com/reef',
  sourceName: 'Example News',
  provider: 'gnews',
);

NewsExplanation explanationFor(ExplainLevel level, {bool full = true}) => NewsExplanation(
      level: level,
      tldr: 'TLDR ${level.label}',
      summary: 'Summary for ${level.label}.',
      keyPoints: const ['One point'],
      hardWords: const [],
      whyItMatters: 'It matters.',
      basedOnFullArticle: full,
      promptVersion: 2,
      quality: 'ok',
    );

/// Answers explain() with [completers] when given (to test the loading UI), else at once.
class FakeNewsRepository implements NewsRepository {
  FakeNewsRepository({this.full = true});

  final bool full;
  final List<ExplainLevel> requested = [];
  final Map<ExplainLevel, Completer<NewsExplanation>> completers = {};
  bool holdAnswers = false;

  @override
  Future<NewsExplanation> explain(NewsArticle a, ExplainLevel level) {
    requested.add(level);
    if (holdAnswers) return (completers[level] = Completer<NewsExplanation>()).future;
    return Future.value(explanationFor(level, full: full));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeLevelPreference implements LevelPreference {
  FakeLevelPreference(this.level);

  ExplainLevel level;
  final List<ExplainLevel> saved = [];

  @override
  Future<ExplainLevel> load() async => level;

  @override
  Future<void> save(ExplainLevel l) async {
    saved.add(l);
    level = l;
  }
}

Future<void> pumpSection(WidgetTester tester, NewsRepository repo, {LevelPreference? preference}) async {
  await tester.pumpWidget(MultiProvider(
    providers: [
      Provider<NewsRepository>.value(value: repo),
      if (preference != null) Provider<LevelPreference>.value(value: preference),
    ],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ExplainSection(article: article)))),
  ));
}

void main() {
  testWidgets('loads automatically at the preferred level, with the AI summary label and tldr', (tester) async {
    final repo = FakeNewsRepository();
    final pref = FakeLevelPreference(ExplainLevel.expert);
    await pumpSection(tester, repo, preference: pref);
    await tester.pumpAndSettle();

    expect(repo.requested, [ExplainLevel.expert]); // no tap needed
    expect(find.text(AppStrings.explainTitle), findsOneWidget); // "AI summary"
    expect(find.text(AppStrings.explainInfo), findsOneWidget);
    expect(find.text('TLDR Expert'), findsOneWidget);
    expect(find.text('Summary for Expert.'), findsOneWidget);
    expect(find.byKey(const ValueKey('explain-preview-notice')), findsNothing); // full article
    expect(pref.saved, isEmpty); // opening is not a choice
  });

  testWidgets('without a saved level it starts at beginner', (tester) async {
    final repo = FakeNewsRepository();
    await pumpSection(tester, repo); // no LevelPreference provided
    await tester.pumpAndSettle();
    expect(repo.requested, [ExplainLevel.beginner]);
    expect(find.text('TLDR Beginner'), findsOneWidget);
  });

  testWidgets('the level the user picks is remembered and used for the next article', (tester) async {
    final repo = FakeNewsRepository();
    final pref = FakeLevelPreference(ExplainLevel.beginner);
    await pumpSection(tester, repo, preference: pref);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Intermediate'));
    await tester.pumpAndSettle();
    expect(pref.saved, [ExplainLevel.intermediate]);
    expect(find.text('TLDR Intermediate'), findsOneWidget);

    // Back to a loaded level: shown at once, no new request, preference updated.
    await tester.tap(find.text('Beginner'));
    await tester.pumpAndSettle();
    expect(repo.requested, [ExplainLevel.beginner, ExplainLevel.intermediate]);
    expect(pref.saved, [ExplainLevel.intermediate, ExplainLevel.beginner]);

    // Next article (a new section) opens at the remembered level.
    await tester.tap(find.text('Expert'));
    await tester.pumpAndSettle();
    final repo2 = FakeNewsRepository();
    await tester.pumpWidget(const SizedBox()); // close the first article
    await pumpSection(tester, repo2, preference: pref);
    await tester.pumpAndSettle();
    expect(repo2.requested, [ExplainLevel.expert]);
  });

  testWidgets('progressive loading messages and a skeleton while the summary is generated', (tester) async {
    final repo = FakeNewsRepository()..holdAnswers = true;
    await pumpSection(tester, repo, preference: FakeLevelPreference(ExplainLevel.beginner));
    await tester.pump(); // preference loaded, request started
    await tester.pump();

    String message() => tester.widget<Text>(find.byKey(const ValueKey('explain-loading-message'))).data!;
    expect(find.byKey(const ValueKey('explain-skeleton')), findsOneWidget);
    expect(message(), AppStrings.explainLoadingSteps[0]); // Reading the article...

    await tester.pump(const Duration(seconds: 3));
    expect(message(), AppStrings.explainLoadingSteps[1]); // Writing your summary...

    await tester.pump(const Duration(seconds: 6));
    expect(message(), AppStrings.explainLoadingSteps[2]); // Almost done...

    repo.completers[ExplainLevel.beginner]!.complete(explanationFor(ExplainLevel.beginner));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explain-skeleton')), findsNothing);
    expect(find.text('TLDR Beginner'), findsOneWidget);
  });

  testWidgets('preview only -> the app says the full article could not be read', (tester) async {
    await pumpSection(tester, FakeNewsRepository(full: false));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explain-preview-notice')), findsOneWidget);
    expect(find.text(AppStrings.explainPreviewOnly), findsOneWidget);
  });

  test('NewsExplanation reads the new optional fields and still accepts the old shape', () {
    final e = NewsExplanation.fromJson({
      'level': 'expert',
      'tldr': ' One line. ',
      'summary': 's',
      'key_points': ['a'],
      'hard_words': [],
      'why_it_matters': 'w',
      'based_on': 'summary',
      'prompt_version': 2,
      'quality': 'flagged',
    });
    expect([e.level, e.tldr, e.promptVersion, e.quality, e.basedOnFullArticle],
        [ExplainLevel.expert, 'One line.', 2, 'flagged', false]);
    final old = NewsExplanation.fromJson(
        {'level': 'beginner', 'summary': 's', 'key_points': [], 'hard_words': [], 'why_it_matters': ''});
    expect([old.tldr, old.promptVersion, old.quality], ['', null, null]);
  });
}
