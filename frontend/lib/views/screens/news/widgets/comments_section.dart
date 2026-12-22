import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/constants/app_strings.dart';
import '../../../../core/constants/input_limits.dart';
import '../../../../core/errors/app_error.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../data/models/comment.dart';
import '../../../../viewmodels/comments_viewmodel.dart';
import '../../../widgets/error_view.dart';

/// "Comments (N)" on the news detail screen: newest first, 20 at a time, live updates,
/// post / delete own / report others. Hidden when no [CommentApi] is provided (e.g. some tests).
class CommentsSection extends StatelessWidget {
  const CommentsSection({super.key, required this.articleUrl, this.liveDelay});

  final String articleUrl;
  final Duration? liveDelay;

  @override
  Widget build(BuildContext context) {
    CommentApi? api;
    try {
      api = context.read<CommentApi>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    return ChangeNotifierProvider(
      create: (_) => CommentsViewModel(api!, articleUrl, liveDelay: liveDelay)..load(),
      child: const _CommentsBody(),
    );
  }
}

class _CommentsBody extends StatelessWidget {
  const _CommentsBody();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CommentsViewModel>();
    final theme = Theme.of(context);
    final comments = vm.comments;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${AppStrings.commentsTitle} (${vm.total})',
          key: const ValueKey('comments-header'),
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        if (vm.isLoading && comments.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))),
          )
        else if (vm.loadError != null)
          ErrorBanner(error: vm.loadError!, onAction: (_) => vm.load())
        else if (comments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(AppStrings.commentsEmpty,
                key: const ValueKey('comments-empty'),
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          )
        else ...[
          for (final c in comments) _CommentTile(comment: c, key: ValueKey('comment-${c.id}')),
          if (vm.hasMore)
            Center(
              child: TextButton(
                onPressed: vm.isLoadingMore
                    ? null
                    : () async {
                        final error = await vm.loadMore();
                        if (error != null && context.mounted) showErrorSnackBar(context, error);
                      },
                child: vm.isLoadingMore
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text(AppStrings.commentShowMore),
              ),
            ),
        ],
        const SizedBox(height: 12),
        const _CommentInput(),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({super.key, required this.comment});

  final Comment comment;

  @override
  Widget build(BuildContext context) {
    final vm = context.read<CommentsViewModel>();
    final theme = Theme.of(context);
    final own = vm.isOwn(comment);
    final name = comment.authorName ?? AppStrings.commentAnonymous;
    final avatar = comment.authorAvatar;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: theme.colorScheme.primaryContainer,
            foregroundImage: avatar != null && avatar.startsWith('http') ? NetworkImage(avatar) : null,
            child: Text(name.characters.first.toUpperCase(),
                style: TextStyle(color: theme.colorScheme.onPrimaryContainer, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(own ? '$name (${AppStrings.commentYou})' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(width: 8),
                    Text(Formatters.timeAgo(comment.createdAt), style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 2),
                Text(comment.body, style: theme.textTheme.bodyMedium?.copyWith(height: 1.4)),
                if (own && comment.isHidden) ...[
                  const SizedBox(height: 6),
                  Row(
                    key: const ValueKey('comment-hidden-note'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.visibility_off_outlined, size: 15, color: theme.colorScheme.error),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(AppStrings.commentHidden,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (own)
            IconButton(
              tooltip: AppStrings.commentDelete,
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => _confirmDelete(context, vm),
            )
          else
            vm.isReported(comment)
                ? Padding(
                    padding: const EdgeInsets.only(top: 12, left: 4),
                    child: Text(AppStrings.commentReported, style: theme.textTheme.bodySmall),
                  )
                : IconButton(
                    tooltip: AppStrings.commentReport,
                    icon: const Icon(Icons.flag_outlined, size: 20),
                    onPressed: () => _confirmReport(context, vm),
                  ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, CommentsViewModel vm) async {
    final ok =
        await _confirm(context, AppStrings.commentDeleteTitle, AppStrings.commentDeleteBody, AppStrings.commentDelete);
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await vm.delete(comment);
    if (error != null) {
      if (context.mounted) showErrorSnackBar(context, error);
    } else {
      messenger.showSnackBar(const SnackBar(content: Text(AppStrings.commentDeleted)));
    }
  }

  Future<void> _confirmReport(BuildContext context, CommentsViewModel vm) async {
    final ok =
        await _confirm(context, AppStrings.commentReportTitle, AppStrings.commentReportBody, AppStrings.commentReport);
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await vm.report(comment);
    if (error != null) {
      if (context.mounted) showErrorSnackBar(context, error);
    } else {
      messenger.showSnackBar(const SnackBar(content: Text(AppStrings.commentReportDone)));
    }
  }

  static Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(AppStrings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return result ?? false;
  }
}

class _CommentInput extends StatefulWidget {
  const _CommentInput();

  @override
  State<_CommentInput> createState() => _CommentInputState();
}

class _CommentInputState extends State<_CommentInput> {
  final _controller = TextEditingController();
  String? _error;

  /// The character counter appears near the limit.
  static const int showCounterFrom = 900;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _post(CommentsViewModel vm) async {
    final invalid = CommentsViewModel.validate(_controller.text);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    final error = await vm.post(_controller.text);
    if (!mounted) return;
    if (error == null) {
      _controller.clear();
      FocusScope.of(context).unfocus();
    } else if (error.kind == ErrorKind.validation) {
      setState(() => _error = error.message);
    } else {
      showErrorSnackBar(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<CommentsViewModel>();
    final empty = _controller.text.trim().isEmpty;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('comment-input'),
            controller: _controller,
            minLines: 1,
            maxLines: 5,
            maxLength: InputLimits.commentMax,
            textCapitalization: TextCapitalization.sentences,
            // Keeps the box (and the Post button row) above the keyboard when it opens.
            scrollPadding: const EdgeInsets.only(bottom: 140),
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) =>
                currentLength >= showCounterFrom ? Text('$currentLength / $maxLength') : null,
            decoration: InputDecoration(
              hintText: AppStrings.commentHint,
              errorText: _error,
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: FilledButton(
            key: const ValueKey('comment-post'),
            onPressed: empty || vm.isPosting ? null : () => _post(vm),
            style: FilledButton.styleFrom(minimumSize: const Size(72, 44)),
            child: vm.isPosting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text(AppStrings.commentPost),
          ),
        ),
      ],
    );
  }
}
