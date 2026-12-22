import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/constants/app_strings.dart';
import '../../../core/constants/input_limits.dart';
import '../../../viewmodels/chat_viewmodel.dart';
import '../../../viewmodels/news_viewmodel.dart';
import '../../widgets/article_list.dart';
import '../../widgets/responsive_center.dart';

/// Search tab: search news from all over the world. Every result is checked by the AI models.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();

  static const _suggestions = [
    'Artificial intelligence',
    'Climate change',
    'Elections',
    'Football',
    'Economy',
    'Health',
    'Space',
    'Cricket',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _search(String text) {
    _ctrl.text = text;
    FocusScope.of(context).unfocus();
    context.read<NewsViewModel>().search(text);
  }

  void _clear() {
    _ctrl.clear();
    context.read<NewsViewModel>().clearSearch();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<NewsViewModel>();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctrl,
          textInputAction: TextInputAction.search,
          keyboardType: TextInputType.text,
          maxLength: InputLimits.searchMax,
          buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
          onSubmitted: _search,
          decoration: InputDecoration(
            hintText: AppStrings.searchNews,
            prefixIcon: const Icon(Icons.search),
            suffixIcon: vm.isSearching
                ? IconButton(tooltip: AppStrings.closeSearch, icon: const Icon(Icons.close), onPressed: _clear)
                : null,
            isDense: true,
            filled: true,
            fillColor: AppColors.surfaceMuted,
            border: OutlineInputBorder(borderRadius: AppRadius.all, borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: AppRadius.all, borderSide: BorderSide.none),
          ),
        ),
      ),
      body: vm.queryTooShort
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(AppStrings.searchTooShort,
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              ),
            )
          : vm.isSearching
              ? ArticleList(
                  state: vm.searchResults,
                  onRefresh: () => vm.search(vm.query),
                  emptyText: AppStrings.noSearchResults,
                  // No news found -> ask the assistant instead (pre-filled, not sent).
                  emptyAction: OutlinedButton.icon(
                    onPressed: () => context.read<ChatStore>().openGeneralWith(vm.query),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: Text(AppStrings.askClarioAbout(vm.query), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  children: [
                    ResponsiveCenter(
                      maxWidth: 800,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(AppStrings.searchHint,
                              style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: AppColors.textMuted)),
                          const SizedBox(height: AppSpacing.xl),
                          Text(AppStrings.searchPopular, style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: AppSpacing.m),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final s in _suggestions) ActionChip(label: Text(s), onPressed: () => _search(s)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}
