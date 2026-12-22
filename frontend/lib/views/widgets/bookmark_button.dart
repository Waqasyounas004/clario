import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/errors/app_error.dart';
import '../../data/models/news_article.dart';
import '../../viewmodels/bookmarks_viewmodel.dart';
import 'error_view.dart';

/// Bookmark icon: saves / removes the article, snackbar "Saved" / "Removed".
/// Hidden when there is no BookmarksViewModel (e.g. widget tests of other screens).
class BookmarkButton extends StatelessWidget {
  const BookmarkButton({super.key, required this.article, this.size = 24});

  final NewsArticle article;
  final double size;

  @override
  Widget build(BuildContext context) {
    final BookmarksViewModel vm;
    try {
      vm = context.watch<BookmarksViewModel>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    if (article.url.isEmpty) return const SizedBox.shrink();
    final saved = vm.isSaved(article.url);
    final theme = Theme.of(context);
    return IconButton(
      iconSize: size,
      visualDensity: VisualDensity.compact,
      tooltip: saved ? 'Remove from saved' : 'Save article',
      icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border,
          color: saved ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant),
      onPressed: () async {
        final messenger = ScaffoldMessenger.of(context);
        try {
          final nowSaved = await vm.toggle(article);
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(nowSaved ? 'Saved' : 'Removed'),
              duration: const Duration(seconds: 2),
            ));
        } on AppError catch (e) {
          if (context.mounted) showErrorSnackBar(context, e);
        }
      },
    );
  }
}
