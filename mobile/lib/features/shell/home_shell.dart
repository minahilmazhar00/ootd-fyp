import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/nav_bar.dart';
import '../closet/closet_screen.dart';
import '../home/home_screen.dart';
import '../saved/saved_screen.dart';
import '../stylist/stylist_screen.dart';

class TabNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void go(int tab) => state = tab;
}

/// Which bottom tab is showing (0 Home, 1 Closet, 2 Stylist, 3 Saved).
final tabProvider = NotifierProvider<TabNotifier, int>(TabNotifier.new);

abstract final class Tabs {
  static const home = 0, closet = 1, stylist = 2, saved = 3;
}

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(tabProvider);
    return PopScope(
      canPop: tab == Tabs.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(tabProvider.notifier).go(Tabs.home);
      },
      child: Scaffold(
        body: IndexedStack(
          index: tab,
          children: const [HomeScreen(), ClosetScreen(), StylistScreen(), SavedScreen()],
        ),
        bottomNavigationBar: OotdNavBar(index: tab, onChanged: ref.read(tabProvider.notifier).go),
      ),
    );
  }
}
