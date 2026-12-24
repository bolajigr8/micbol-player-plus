import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_colors.dart';
import '../../constants/app_spacing.dart';
import '../../constants/app_strings.dart';
import '../../core/edition.dart';
import '../../core/platform/platform_providers.dart';
import '../../core/services/routes.dart';

/// Lets a tab's top bar open the side menu of the shell around it (null outside the tabs).
class SideMenuScope extends InheritedWidget {
  const SideMenuScope({super.key, required this.open, required super.child});

  final VoidCallback open;

  static SideMenuScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SideMenuScope>();

  @override
  bool updateShouldNotify(SideMenuScope oldWidget) => false;
}

/// "Sunrise menu" (phone test round 4): every part of the app in one place, opened from ☰ on the tabs or by swiping
/// from the left edge. Our own look: a warm sunrise header, sections, and the same soft orange pill as the dock.
class SideMenu extends ConsumerWidget {
  const SideMenu({super.key, required this.currentTab, required this.onTab, required this.onCut});

  /// The open tab (0 Home · 1 Music · 2 Videos · 3 Playlists · 4 Cut).
  final int currentTab;
  final ValueChanged<int> onTab;

  /// "Cut audio": choose a file, then the editor (run by the shell, which stays when the menu closes).
  final VoidCallback onCut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final version = ref.watch(appVersionProvider).value;

    // Closes the menu first, then goes on (a pushed screen opens above the closed menu).
    void go(VoidCallback action) {
      Navigator.of(context).pop();
      action();
    }

    void tab(int index) => go(() => onTab(index));
    final router = GoRouter.of(context);
    void push(String route) => go(() => unawaited(router.push(route)));

    return Drawer(
      width: 304,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(28))),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const _Sunrise(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              children: [
                const _Section(AppStrings.menuPlay),
                _Item(Icons.home_rounded, AppStrings.tabHome, selected: currentTab == 0, onTap: () => tab(0)),
                _Item(Icons.music_note_rounded, AppStrings.tabMusic, selected: currentTab == 1, onTap: () => tab(1)),
                _Item(
                  Icons.video_library_rounded,
                  AppStrings.tabVideos,
                  selected: currentTab == 2,
                  onTap: () => tab(2),
                ),
                _Item(
                  Icons.queue_music_rounded,
                  AppStrings.tabPlaylists,
                  selected: currentTab == 3,
                  onTap: () => tab(3),
                ),
                _Item(Icons.search_rounded, AppStrings.menuSearchMusic, onTap: () => push(AppRoutes.searchOf('audio'))),
                _Item(
                  Icons.manage_search_rounded,
                  AppStrings.menuSearchVideos,
                  onTap: () => push(AppRoutes.searchOf('video')),
                ),
                // D-40: MICBOL Player Plus only.
                if (isPlus) _Item(Icons.download_rounded, AppStrings.dlTitle, onTap: () => push(AppRoutes.downloader)),
                const _Section(AppStrings.menuMake),
                _Item(Icons.content_cut_rounded, AppStrings.menuCutAudio, onTap: () => go(onCut)),
                _Item(
                  Icons.library_music_rounded,
                  AppStrings.menuMyClips,
                  selected: currentTab == 4,
                  onTap: () => tab(4),
                ),
                _Item(Icons.record_voice_over_rounded, AppStrings.menuNotes, onTap: () => push(AppRoutes.notes)),
                _Item(Icons.auto_awesome_rounded, AppStrings.menuNotesGuide, onTap: () => push(AppRoutes.notesGuide)),
                const _Section(AppStrings.menuApp),
                _Item(Icons.settings_rounded, AppStrings.settings, onTap: () => push(AppRoutes.settings)),
                _Item(
                  Icons.battery_saver_rounded,
                  AppStrings.keepPlayingTitle,
                  onTap: () => push(AppRoutes.backgroundHelp),
                ),
                _Item(Icons.shield_rounded, AppStrings.privacyTitle, onTap: () => push(AppRoutes.privacy)),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.md + MediaQuery.paddingOf(context).bottom,
            ),
            child: Row(
              children: [
                Icon(Icons.wifi_off_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    version == null ? AppStrings.menuFooter : '${AppStrings.menuFooter} · v$version',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The warm header: a sunrise gradient, a glowing sun badge with a play mark, the name and what the app does.
class _Sunrise extends StatelessWidget {
  const _Sunrise();

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, top + AppSpacing.lg, AppSpacing.lg, AppSpacing.lg),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFB25B), AppColors.accent, Color(0xFFD9541E)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.95),
              boxShadow: [BoxShadow(color: Colors.white.withValues(alpha: 0.45), blurRadius: 18, spreadRadius: 2)],
            ),
            child: const Icon(Icons.play_arrow_rounded, size: 36, color: Color(0xFFD9541E)),
          ),
          const SizedBox(height: AppSpacing.md),
          const Text(
            AppStrings.appName,
            style: TextStyle(color: AppColors.onAccent, fontSize: 22, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppStrings.menuTagline,
            style: TextStyle(color: AppColors.onAccent.withValues(alpha: 0.8), fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xs),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.w700,
          color: theme.brightness == Brightness.dark ? AppColors.accentTextDark : AppColors.accentTextLight,
        ),
      ),
    );
  }
}

/// One line of the menu; the open tab sits on the soft orange pill (as in the dock).
class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, {required this.onTap, this.selected = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = selected ? AppColors.onAccent : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 1),
      child: Material(
        color: selected ? AppColors.accent.withValues(alpha: 0.9) : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  Icon(icon, size: 22, color: selected ? color : theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: color,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
