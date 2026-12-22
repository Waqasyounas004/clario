import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/constants/news_countries.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../../viewmodels/news_viewmodel.dart';
import '../../widgets/article_list.dart';

/// Home tab: trending news in category tabs, with a country picker.
/// Every article shows the fake news, clickbait and category results from the backend.
class NewsFeedScreen extends StatelessWidget {
  const NewsFeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final userName = context.select<AuthViewModel, String?>((vm) => vm.user?.name);
    final country = context.select<NewsViewModel, NewsCountry>((vm) => vm.country);

    return DefaultTabController(
      length: NewsViewModel.tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.newsTitle, style: TextStyle(fontWeight: FontWeight.w700)),
              if (userName != null && userName.isNotEmpty)
                Text('Hi, $userName', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          actions: [_CountryButton(selected: country)],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in NewsViewModel.tabs) Tab(text: t.label)],
          ),
        ),
        // The key includes the country, so changing country rebuilds the tabs and they reload.
        body: TabBarView(children: [
          for (final t in NewsViewModel.tabs) _NewsTabView(key: ValueKey('${t.id}-${country.code}'), tab: t),
        ]),
      ),
    );
  }
}

/// Top-bar button that shows the selected country and opens the country list.
class _CountryButton extends StatelessWidget {
  const _CountryButton({required this.selected});

  final NewsCountry selected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<NewsCountry>(
      tooltip: AppStrings.chooseCountry,
      initialValue: selected,
      onSelected: (c) => context.read<NewsViewModel>().setCountry(c),
      itemBuilder: (_) => [
        for (final c in NewsCountries.all)
          CheckedPopupMenuItem<NewsCountry>(
            value: c,
            checked: c.code == selected.code,
            child: Text(c.name),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.public, size: 20),
            const SizedBox(width: 4),
            Text(selected.isWorldwide ? 'Worldwide' : selected.code!.toUpperCase()),
            const Icon(Icons.arrow_drop_down),
          ],
        ),
      ),
    );
  }
}

/// The news list of one tab. Loads the first time it is shown; pull down to refresh.
class _NewsTabView extends StatefulWidget {
  const _NewsTabView({super.key, required this.tab});

  final NewsTab tab;

  @override
  State<_NewsTabView> createState() => _NewsTabViewState();
}

class _NewsTabViewState extends State<_NewsTabView> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true; // keep the scroll position when switching tabs

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<NewsViewModel>().loadTab(widget.tab));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final vm = context.watch<NewsViewModel>();
    return ArticleList(
      state: vm.feed(widget.tab.id),
      onRefresh: () => vm.loadTab(widget.tab, force: true),
      emptyText: AppStrings.noNews,
    );
  }
}
