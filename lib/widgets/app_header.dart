import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../constants/app_strings.dart';
import '../core/services/routes.dart';
import '../features/shell/side_menu.dart';

/// Top bar of each tab: title, optional buttons (search), menu with Refresh (optional) and Settings (D-08).
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader({super.key, required this.title, this.actions = const [], this.onRefresh, this.bottom});

  final String title;
  final List<Widget> actions;

  /// When set, the menu has a "Refresh" item.
  final VoidCallback? onRefresh;

  /// Tabs under the title (Music: Folders, Songs …).
  final PreferredSizeWidget? bottom;

  static const String _refresh = 'refresh';

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    // On a tab's first screen: ☰ opens the side menu (phone test round 4). Deeper screens keep their back arrow.
    final menu = SideMenuScope.maybeOf(context);
    final showMenu = menu != null && !(ModalRoute.of(context)?.canPop ?? false);
    return AppBar(
      leading: showMenu
          ? IconButton(tooltip: AppStrings.menuOpen, icon: const Icon(Icons.menu_rounded), onPressed: menu.open)
          : null,
      title: Text(title),
      bottom: bottom,
      actions: [
        ...actions,
        PopupMenuButton<String>(
          tooltip: AppStrings.moreOptions,
          icon: const Icon(Icons.more_vert_rounded),
          onSelected: (value) {
            if (value == AppRoutes.settings) unawaited(context.push(AppRoutes.settings));
            if (value == _refresh) onRefresh?.call();
          },
          itemBuilder: (context) => [
            if (onRefresh != null) const PopupMenuItem(value: _refresh, child: Text(AppStrings.refresh)),
            const PopupMenuItem(value: AppRoutes.settings, child: Text(AppStrings.settings)),
          ],
        ),
      ],
    );
  }
}
