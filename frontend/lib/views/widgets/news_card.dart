import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/news_article.dart';
import 'analysis_badges.dart';
import 'bookmark_button.dart';
import 'news_image.dart';

/// One article in the news list: image, source + time, title, summary and model results.
class NewsCard extends StatelessWidget {
  const NewsCard({super.key, required this.article, this.onTap});

  final NewsArticle article;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (article.hasImage) NewsImage(url: article.image, height: 190),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.l, AppSpacing.m, AppSpacing.xs, AppSpacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          article.sourceName.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: AppColors.accent, letterSpacing: 0.6),
                        ),
                      ),
                      Text(Formatters.timeAgo(article.publishedAt),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSubtle)),
                      BookmarkButton(article: article, size: 22),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.m),
                    child: Text(
                      article.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.headline(19),
                    ),
                  ),
                  if (article.description != null && article.description!.trim().isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.s),
                    Text(
                      article.description!.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.m),
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.m),
                    child: AnalysisBadges(article: article),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
