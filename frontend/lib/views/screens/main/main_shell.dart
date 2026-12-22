import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../widgets/app_logo.dart';
import '../../../core/constants/app_strings.dart';
import '../../../viewmodels/chat_viewmodel.dart';
import '../chat/chat_screen.dart';
import '../check/check_screen.dart';
import '../news/news_feed_screen.dart';
import '../profile/profile_screen.dart';
import '../search/search_screen.dart';

/// Screen after login: bottom navigation bar with Home, Search, Ask, Check and Profile.
/// IndexedStack keeps every tab alive, so switching tabs keeps the scroll position and loaded news.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;
  late final ChatStore _chats;
  late int _seenAskRequests;

  static const int askTab = 2;

  static const _pages = <Widget>[
    NewsFeedScreen(),
    SearchScreen(),
    ChatScreen.general(),
    CheckScreen(),
    ProfileScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _chats = context.read<ChatStore>();
    _seenAskRequests = _chats.openGeneralRequests;
    _chats.addListener(_onChats);
  }

  /// Search -> "Ask Clario about ..." opens the Ask tab.
  void _onChats() {
    if (_chats.openGeneralRequests == _seenAskRequests || !mounted) return;
    _seenAskRequests = _chats.openGeneralRequests;
    setState(() => _index = askTab);
  }

  @override
  void dispose() {
    _chats.removeListener(_onChats);
    super.dispose();
  }

  static const _destinations = [
    (Icons.newspaper_outlined, Icons.newspaper, AppStrings.navHome),
    (Icons.search_outlined, Icons.search, AppStrings.navSearch),
    (Icons.chat_bubble_outline, Icons.chat_bubble, AppStrings.navAsk),
    (Icons.fact_check_outlined, Icons.fact_check, AppStrings.navCheck),
    (Icons.person_outline, Icons.person, AppStrings.navProfile),
  ];

  void _select(int i) {
    FocusScope.of(context).unfocus(); // close the keyboard when changing tab
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    final body = IndexedStack(index: _index, children: _pages);
    // Wide screens (web / tablet): navigation rail on the left; phones: bottom bar.
    if (MediaQuery.sizeOf(context).width >= 900) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _select,
              labelType: NavigationRailLabelType.all,
              minWidth: 88,
              leading: const Padding(
                padding: EdgeInsets.symmetric(vertical: AppSpacing.l),
                child: AppLogo(size: 32),
              ),
              destinations: [
                for (final d in _destinations)
                  NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _select,
          destinations: [
            for (final d in _destinations)
              NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
          ],
        ),
      ),
    );
  }
}
