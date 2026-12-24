import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../constants/app_spacing.dart';
import '../../constants/app_strings.dart';

/// One tab of the dock.
class _TabItem {
  const _TabItem(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<_TabItem> _tabs = [
  _TabItem(AppStrings.tabHome, Icons.home_outlined, Icons.home_rounded),
  _TabItem(AppStrings.tabMusic, Icons.music_note_outlined, Icons.music_note_rounded),
  _TabItem(AppStrings.tabVideos, Icons.video_library_outlined, Icons.video_library_rounded),
  _TabItem(AppStrings.tabPlaylists, Icons.queue_music_outlined, Icons.queue_music_rounded),
  _TabItem(AppStrings.tabCut, Icons.content_cut_outlined, Icons.content_cut_rounded),
];

/// "Sunrise dock": a floating, rounded tab bar (Home · Music · Videos · Playlists · Cut, D-08 + phone test round 1).
///
/// * A soft orange glow pill slides (with a little spring) to the tab you tap,
///   with a thin "sunrise" line glowing on its top edge.
/// * The chosen icon turns filled and pops; labels always stay visible (simple for everyone).
/// * A light tick on tap; no animation when the phone asks to remove animations.
/// The screen content scrolls behind the dock (`Scaffold.extendBody` in HomeShell).
class AppTabBar extends StatelessWidget {
  const AppTabBar({super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const double dockHeight = 68;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final noMotion = MediaQuery.disableAnimationsOf(context);
    final slide = noMotion ? Duration.zero : const Duration(milliseconds: 420);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm + bottomInset),
      child: Container(
        height: dockHeight,
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: isDark ? 1 : 0.7)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.40 : 0.06),
              blurRadius: 18,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = constraints.maxWidth / _tabs.length;
            return Stack(
              children: [
                // The sliding glow pill behind the chosen tab.
                AnimatedPositioned(
                  duration: slide,
                  curve: Curves.easeOutBack,
                  left: itemWidth * currentIndex + 6,
                  top: 6,
                  bottom: 6,
                  width: itemWidth - 12,
                  child: _GlowPill(color: scheme.primary, isDark: isDark),
                ),
                Row(
                  children: [
                    for (var i = 0; i < _tabs.length; i++)
                      SizedBox(
                        width: itemWidth,
                        child: _DockButton(
                          item: _tabs[i],
                          selected: i == currentIndex,
                          noMotion: noMotion,
                          onTap: () {
                            if (i != currentIndex) HapticFeedback.selectionClick();
                            onTap(i);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _GlowPill extends StatelessWidget {
  const _GlowPill({required this.color, required this.isDark});

  final Color color;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: isDark ? 0.30 : 0.26),
            color.withValues(alpha: isDark ? 0.12 : 0.10),
          ],
        ),
      ),
      child: Align(
        alignment: Alignment.topCenter,
        // The thin "sunrise" line on the top edge of the pill.
        child: Container(
          width: 26,
          height: 3,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(3)),
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 8)],
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({required this.item, required this.selected, required this.noMotion, required this.onTap});

  final _TabItem item;
  final bool selected;
  final bool noMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fast = noMotion ? Duration.zero : const Duration(milliseconds: 260);
    final iconColor = selected ? scheme.secondary : scheme.onSurfaceVariant;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        radius: 34,
        highlightShape: BoxShape.rectangle,
        containedInkWell: false,
        splashColor: scheme.primary.withValues(alpha: 0.12),
        highlightColor: Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.12 : 1,
              duration: fast,
              curve: Curves.easeOutBack,
              child: AnimatedSwitcher(
                duration: fast,
                transitionBuilder: (child, anim) => ScaleTransition(scale: anim, child: child),
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  key: ValueKey(selected),
                  size: 24,
                  color: iconColor,
                ),
              ),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: fast,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.1,
                letterSpacing: 0.2,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
              child: Text(item.label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
            ),
          ],
        ),
      ),
    );
  }
}
