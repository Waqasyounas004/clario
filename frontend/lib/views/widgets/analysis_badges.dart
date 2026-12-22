import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../data/models/news_article.dart';

/// Colours used for the model results everywhere in the app.
class AnalysisColors {
  AnalysisColors._();

  static const Color real = AppColors.real;
  static const Color fake = AppColors.fake;
  static const Color clickbait = AppColors.clickbait;
  static const Color neutral = AppColors.uncertain;

  static Color forFake(FakeNewsResult r) => r.isUncertain ? neutral : (r.isFake ? fake : real);
  static Color forClickbait(ClickbaitResult r) => r.isClickbait ? clickbait : neutral;
}

IconData fakeNewsIcon(FakeNewsResult r) =>
    r.isUncertain ? Icons.help_outline : (r.isFake ? Icons.gpp_bad_outlined : Icons.verified_outlined);

String percent(double value) => '${(value * 100).round()}%';

/// Small coloured pill: icon + text.
class AnalysisBadge extends StatelessWidget {
  const AnalysisBadge({super.key, required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.tintOf(color),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            text,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The 3 model results of an article as a row of badges.
class AnalysisBadges extends StatelessWidget {
  const AnalysisBadges({super.key, required this.article});

  final NewsArticle article;

  @override
  Widget build(BuildContext context) {
    final fake = article.fakeNews;
    final clickbait = article.clickbait;
    final category = article.category;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (fake != null)
          AnalysisBadge(
            icon: fakeNewsIcon(fake),
            text: '${fake.displayLabel} ${percent(fake.confidence)}',
            color: AnalysisColors.forFake(fake),
          ),
        if (clickbait != null && clickbait.isClickbait)
          const AnalysisBadge(
            icon: Icons.warning_amber_rounded,
            text: 'Clickbait',
            color: AnalysisColors.clickbait,
          ),
        if (category != null)
          AnalysisBadge(
            icon: Icons.sell_outlined,
            text: category.displayName,
            color: AppColors.textMuted,
          ),
      ],
    );
  }
}
