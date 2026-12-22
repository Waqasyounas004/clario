import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/models/chat_message.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/news_article.dart';
import '../../../data/repositories/news_repository.dart';
import '../../widgets/bookmark_button.dart';
import '../../widgets/analysis_badges.dart';
import '../../widgets/analysis_result_tiles.dart';
import '../../widgets/news_image.dart';
import '../../widgets/responsive_center.dart';
import 'widgets/comments_section.dart';
import 'widgets/explain_section.dart';

/// Full view of one article: image, summary, the 3 model results, and a link to the full story.
/// Articles without model results (e.g. a source from a chat answer) are analysed here with the
/// same FastAPI endpoints the feed uses.
class NewsDetailScreen extends StatefulWidget {
  const NewsDetailScreen({super.key, required this.article});

  /// Null when the page was opened by a browser refresh on Web (route arguments are lost).
  final NewsArticle? article;

  @override
  State<NewsDetailScreen> createState() => _NewsDetailScreenState();
}

class _NewsDetailScreenState extends State<NewsDetailScreen> {
  late NewsArticle? _article = widget.article;
  bool _analyzing = false;

  @override
  void initState() {
    super.initState();
    final a = _article;
    if (a != null && a.needsAnalysis) _analyze(a);
  }

  Future<void> _analyze(NewsArticle a) async {
    setState(() => _analyzing = true);
    try {
      final result = await context.read<ArticleAnalyzer>().analyze(a);
      if (mounted) setState(() => _article = result);
    } catch (_) {
      // The article is still readable; the analysis section just stays empty.
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  Future<void> _openFullArticle(BuildContext context, String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(AppStrings.cannotOpenLink)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _article;
    if (a == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text(AppStrings.articleNotAvailable)),
      );
    }
    final theme = Theme.of(context);
    final summary = a.description?.trim();
    final preview = _cleanPreview(a.content);

    return Scaffold(
      appBar: AppBar(
        title: Text(a.sourceName, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [BookmarkButton(article: a)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
        children: [
          ResponsiveCenter(
            maxWidth: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: AppSpacing.xl),
                Text(
                  a.sourceName.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(color: AppColors.accent, letterSpacing: 0.6),
                ),
                const SizedBox(height: AppSpacing.s),
                Text(a.title, style: AppFonts.headline(28)),
                const SizedBox(height: AppSpacing.s),
                Text(
                  Formatters.timeAgo(a.publishedAt),
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textSubtle),
                ),
                const SizedBox(height: AppSpacing.l),
                AnalysisBadges(article: a),
                if (a.hasImage) ...[
                  const SizedBox(height: AppSpacing.l),
                  NewsImage(url: a.image, height: 300, borderRadius: AppRadius.all),
                ],
                if (summary != null && summary.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.l),
                  Text(summary, style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17)),
                ],
                if (preview != null && preview != summary) ...[
                  const SizedBox(height: AppSpacing.m),
                  Text(preview, style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.textMuted)),
                ],
                const SizedBox(height: AppSpacing.xl),
                ExplainSection(article: a),
                const SizedBox(height: AppSpacing.l),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pushNamed(
                    context,
                    AppRoutes.articleChat,
                    arguments: ChatArticle(title: a.title, description: a.description, url: a.url),
                  ),
                  icon: const Icon(Icons.chat_bubble_outline),
                  label: const Text(AppStrings.askAboutArticle),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
                const SizedBox(height: AppSpacing.m),
                FilledButton.icon(
                  onPressed: () => _openFullArticle(context, a.url),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text(AppStrings.readFullArticle),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
                const SizedBox(height: AppSpacing.xxl),
                Text(AppStrings.aiAnalysis, style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(AppStrings.aiAnalysisNote, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.textMuted)),
                const SizedBox(height: AppSpacing.l),
                if (_analyzing)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
                        SizedBox(width: 12),
                        Expanded(child: Text(AppStrings.checkingArticle)),
                      ],
                    ),
                  ),
                if (a.fakeNews != null) FakeNewsTile(result: a.fakeNews!),
                if (a.clickbait != null) ClickbaitTile(result: a.clickbait!),
                if (a.category != null) CategoryTile(result: a.category!),
                const SizedBox(height: AppSpacing.xl),
                CommentsSection(articleUrl: a.url),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// GNews content ends with "... [1234 chars]" - remove that marker.
  static String? _cleanPreview(String? content) {
    if (content == null) return null;
    final text = content.replaceAll(RegExp(r'\s*\[\+?\d+ chars\]\s*$'), '').trim();
    return text.isEmpty ? null : text;
  }
}
