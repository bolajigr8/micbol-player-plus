import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_strings.dart';
import '../../core/edition.dart';
import '../downloader/widgets/shared_link_listener.dart';
import '../editor/screens/editor_screen.dart';
import '../library/screens/choose_file_screen.dart';
import '../open_with/incoming_listener.dart';
import '../player/providers/player_controller.dart';
import '../player/widgets/continue_bar.dart';
import '../player/widgets/mini_player.dart';
import 'app_tab_bar.dart';
import 'side_menu.dart';

/// Tab shell: 5 preserved tabs, the mini player (when something plays), the Sunrise dock and the side menu (☰).
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static final GlobalKey<ScaffoldState> _scaffold = GlobalKey<ScaffoldState>(debugLabel: 'home shell');

  void _goTab(int index) {
    navigationShell.goBranch(
      index,
      // Tapping the active tab again returns to that tab's first screen.
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A file that can't be played: one short, kind message (wherever the person is in the tabs).
    ref.listen(playerControllerProvider.select((s) => s.errorCount), (before, now) {
      if (now > (before ?? 0)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(duration: Duration(seconds: 2), content: Text(AppStrings.playFailed)));
      }
    });
    final shell = IncomingListener(
      child: Scaffold(
        key: _scaffold,
        drawer: SideMenu(
          currentTab: navigationShell.currentIndex,
          onTab: _goTab,
          onCut: () async {
            final request = await chooseFileToEdit(context, title: AppStrings.chooseFileToCut);
            if (request != null && context.mounted) openEditor(context, request);
          },
        ),
        // Content scrolls behind the floating mini player + dock; Flutter adds their height to the
        // bottom padding that lists and SafeArea see, so nothing is hidden under them.
        extendBody: true,
        body: SideMenuScope(open: () => _scaffold.currentState?.openDrawer(), child: navigationShell),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayer(),
            const ContinueBar(),
            AppTabBar(currentIndex: navigationShell.currentIndex, onTap: _goTab),
          ],
        ),
      ),
    );
    // D-40: links shared from YouTube, Facebook … open the downloader (MICBOL Player Plus only).
    return isPlus ? SharedLinkListener(child: shell) : shell;
  }
}
