import 'package:calrio_app/data/models/news_article.dart';
import 'package:calrio_app/data/models/news_explanation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('K4: fake news confidence below 0.65 is shown as Uncertain', () {
    const low = FakeNewsResult(label: 'Fake', confidence: 0.6);
    const high = FakeNewsResult(label: 'Fake', confidence: 0.9);
    expect(low.isUncertain, isTrue);
    expect(low.isFake, isFalse);
    expect(low.displayLabel, 'Uncertain');
    expect(high.displayLabel, 'Fake');
    expect(const FakeNewsResult(label: 'Real', confidence: 0.65).displayLabel, 'Real');
  });

  test('impact is optional: old cached explanations without it still parse', () {
    final base = {'level': 'beginner', 'summary': 's', 'key_points': [], 'hard_words': [], 'why_it_matters': 'w'};
    expect(NewsExplanation.fromJson(base).impact, isEmpty);
    final withImpact = NewsExplanation.fromJson({
      ...base,
      'impact': {
        'political': 'P',
        'economic': 'E',
        'social': 'S',
        'environmental': 'No clear impact mentioned in the article.'
      },
    });
    expect(withImpact.impact.keys, NewsExplanation.impactAreas);
    expect(NewsExplanation.fromJson({...base, 'impact': 'bad'}).impact, isEmpty);
  });
}
