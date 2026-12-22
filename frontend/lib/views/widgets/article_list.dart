import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/routes/app_routes.dart';
import '../../data/models/news_article.dart';
import '../../viewmodels/news_viewmodel.dart';
import 'error_view.dart';
import 'loading_indicator.dart';
import 'news_card.dart';
import 'responsive_center.dart';

/// Loading / error / empty / list states, shared by tabs and search.
class ArticleList extends StatelessWidget {
  const ArticleList({
    super.key,
    required this.state,
    required this.onRefresh,
    required this.emptyText,
    this.emptyAction,
  });

  final NewsFeedState state;
  final Future<void> Function() onRefresh;
  final String emptyText;

  /// Optional button under the empty text (Search: "Ask Clario about ...").
  final Widget? emptyAction;

  /// Pull-to-refresh. When the refresh fails but old articles are still on screen,
  /// the list stays and a snackbar tells the user what went wrong (with Retry).
  Future<void> _refresh(BuildContext context) async {
    await onRefresh();
    final error = state.error;
    if (!context.mounted || error == null || state.isEmpty) return;
    showErrorSnackBar(context, error, onRetry: () => _refresh(context));
  }

  @override
  Widget build(BuildContext context) {
    if (state.loading && state.isEmpty) {
      return const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LoadingIndicator(),
          SizedBox(height: 12),
          Text(AppStrings.analyzingNews),
        ],
      );
    }
    if (state.error != null && state.isEmpty) {
      return ErrorView(error: state.error!, onRetry: onRefresh);
    }
    if (state.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _refresh(context),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 120),
            Center(child: Text(emptyText, textAlign: TextAlign.center)),
            if (emptyAction != null) ...[const SizedBox(height: 12), Center(child: emptyAction)],
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _refresh(context),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 12),
        itemCount: state.articles.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final NewsArticle article = state.articles[i];
          return ResponsiveCenter(
            maxWidth: 800,
            child: NewsCard(
              article: article,
              onTap: () => Navigator.pushNamed(context, AppRoutes.newsDetail, arguments: article),
            ),
          );
        },
      ),
    );
  }
}
