import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../data/models/news_article.dart';
import 'analysis_badges.dart';

/// Card with a title, a coloured result, a confidence bar and an explanation.
class AnalysisResultTile extends StatelessWidget {
  const AnalysisResultTile({
    super.key,
    required this.icon,
    required this.title,
    required this.result,
    required this.confidence,
    required this.color,
    required this.explanation,
  });

  final IconData icon;
  final String title;
  final String result;
  final double confidence;
  final Color color;
  final String explanation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.m),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(width: AppSpacing.s),
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s, vertical: AppSpacing.xs),
                  decoration: BoxDecoration(color: AppColors.tintOf(color), borderRadius: BorderRadius.circular(6)),
                  child: Text(result,
                      style: theme.textTheme.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.m),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: confidence.clamp(0, 1),
                minHeight: 6,
                color: color,
                backgroundColor: AppColors.surfaceMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Text('Confidence ${percent(confidence)}',
                style: theme.textTheme.labelMedium?.copyWith(color: AppColors.textMuted)),
            const SizedBox(height: AppSpacing.xs),
            Text(explanation, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted)),
          ],
        ),
      ),
    );
  }
}

class FakeNewsTile extends StatelessWidget {
  const FakeNewsTile({super.key, required this.result});

  final FakeNewsResult result;

  @override
  Widget build(BuildContext context) {
    return AnalysisResultTile(
      icon: fakeNewsIcon(result),
      title: AppStrings.fakeNewsCheck,
      result: result.displayLabel,
      confidence: result.confidence,
      color: AnalysisColors.forFake(result),
      explanation: result.isUncertain
          ? AppStrings.fakeNewsUnsure
          : (result.isFake ? AppStrings.fakeNewsFake : AppStrings.fakeNewsReal),
    );
  }
}

class ClickbaitTile extends StatelessWidget {
  const ClickbaitTile({super.key, required this.result});

  final ClickbaitResult result;

  @override
  Widget build(BuildContext context) {
    return AnalysisResultTile(
      icon: result.isClickbait ? Icons.warning_amber_rounded : Icons.title,
      title: AppStrings.clickbaitCheck,
      result: result.label,
      confidence: result.confidence,
      color: AnalysisColors.forClickbait(result),
      explanation: result.isClickbait ? AppStrings.clickbaitYes : AppStrings.clickbaitNo,
    );
  }
}

class CategoryTile extends StatelessWidget {
  const CategoryTile({super.key, required this.result});

  final CategoryResult result;

  @override
  Widget build(BuildContext context) {
    final others = result.top3
        .map((c) => '${c.category[0].toUpperCase()}${c.category.substring(1)} ${percent(c.confidence)}')
        .join(' · ');
    return AnalysisResultTile(
      icon: Icons.sell_outlined,
      title: AppStrings.categoryCheck,
      result: result.displayName,
      confidence: result.confidence,
      color: Theme.of(context).colorScheme.primary,
      explanation: result.lowConfidence ? '${AppStrings.categoryUnsure}\nTop 3: $others' : 'Top 3: $others',
    );
  }
}
