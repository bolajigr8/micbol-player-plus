import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/services/routes.dart';
import '../../../providers/theme_provider.dart';
import '../../dev/lab_config.dart';
import '../../library/providers/library_providers.dart';
import '../../library/widgets/library_list.dart' show listPadding;
import '../../video/providers/video_settings.dart';

/// Settings. S0 has the look (theme) choice; more settings arrive with each stage.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(themeSettingsProvider);
    final notifier = ref.read(themeSettingsProvider.notifier);
    final library = ref.watch(librarySettingsProvider);
    final libraryNotifier = ref.read(librarySettingsProvider.notifier);
    final video = ref.watch(videoSettingsProvider);
    final videoNotifier = ref.read(videoSettingsProvider.notifier);
    final version = ref.watch(appVersionProvider).value;
    final hidden = library.rules.hiddenFolders;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.settings)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          const _SectionTitle(AppStrings.lookTitle),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            child: SegmentedButton<ThemeChoice>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeChoice.system, label: Text(AppStrings.lookSystem)),
                ButtonSegment(value: ThemeChoice.light, label: Text(AppStrings.lookLight)),
                ButtonSegment(value: ThemeChoice.dark, label: Text(AppStrings.lookDark)),
              ],
              selected: {look.choice},
              onSelectionChanged: (picked) => unawaited(notifier.setChoice(picked.first)),
            ),
          ),
          SwitchListTile(
            title: const Text(AppStrings.pureBlack),
            subtitle: const Text(AppStrings.pureBlackHint),
            value: look.pureBlack,
            onChanged: (value) => unawaited(notifier.setPureBlack(value)),
          ),
          const Divider(height: AppSpacing.lg),
          const _SectionTitle(AppStrings.libraryTitle),
          SwitchListTile(
            title: const Text(AppStrings.hideShort),
            subtitle: const Text(AppStrings.hideShortHint),
            value: library.rules.hideShort,
            onChanged: (value) => unawaited(libraryNotifier.setHideShort(value)),
          ),
          SwitchListTile(
            title: const Text(AppStrings.hideVoiceNotes),
            subtitle: const Text(AppStrings.hideVoiceNotesHint),
            value: library.rules.hideVoiceNotes,
            onChanged: (value) => unawaited(libraryNotifier.setHideVoiceNotes(value)),
          ),
          ListTile(
            title: const Text(AppStrings.hiddenFolders),
            subtitle: Text(
              hidden.isEmpty ? AppStrings.hiddenFoldersNone : AppStrings.hiddenFoldersCount(hidden.length),
            ),
            trailing: hidden.isEmpty ? null : const Icon(Icons.chevron_right_rounded),
            onTap: hidden.isEmpty ? null : () => unawaited(_showHiddenFolders(context)),
          ),
          const Divider(height: AppSpacing.lg),
          const _SectionTitle(AppStrings.videoSettingsTitle),
          SwitchListTile(
            title: const Text(AppStrings.swipeLevels),
            subtitle: const Text(AppStrings.swipeLevelsBody),
            value: video.swipeLevels,
            onChanged: (value) => unawaited(videoNotifier.setSwipeLevels(value)),
          ),
          SwitchListTile(
            title: const Text(AppStrings.swipeSeek),
            value: video.swipeSeek,
            onChanged: (value) => unawaited(videoNotifier.setSwipeSeek(value)),
          ),
          SwitchListTile(
            title: const Text(AppStrings.doubleTapSkip),
            subtitle: const Text(AppStrings.doubleTapSkipBody),
            value: video.doubleTap,
            onChanged: (value) => unawaited(videoNotifier.setDoubleTap(value)),
          ),
          SwitchListTile(
            title: const Text(AppStrings.pinchZoom),
            value: video.pinchZoom,
            onChanged: (value) => unawaited(videoNotifier.setPinchZoom(value)),
          ),
          SwitchListTile(
            title: const Text(AppStrings.autoPip),
            subtitle: const Text(AppStrings.autoPipBody),
            value: video.autoPip,
            onChanged: (value) => unawaited(videoNotifier.setAutoPip(value)),
          ),
          const Divider(height: AppSpacing.lg),
          const _SectionTitle(AppStrings.helpTitle),
          ListTile(
            leading: const Icon(Icons.battery_saver_outlined),
            title: const Text(AppStrings.keepPlayingTitle),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => unawaited(context.push(AppRoutes.backgroundHelp)),
          ),
          const Divider(height: AppSpacing.lg),
          const _SectionTitle(AppStrings.aboutTitle),
          ListTile(
            title: Text(
              version == null ? AppStrings.appName : '${AppStrings.appName} · ${AppStrings.versionLabel(version)}',
            ),
            subtitle: Text(
              AppStrings.aboutBody,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text(AppStrings.privacyTitle),
            subtitle: const Text(AppStrings.privacySubtitle),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => unawaited(context.push(AppRoutes.privacy)),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text(AppStrings.licencesTitle),
            subtitle: const Text(AppStrings.licencesSubtitle),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () =>
                showLicensePage(context: context, applicationName: AppStrings.appName, applicationVersion: version),
          ),
          if (kLabEnabled)
            ListTile(
              leading: const Icon(Icons.science_outlined),
              title: const Text('Test lab (developer)'),
              onTap: () => context.push(AppRoutes.lab),
            ),
        ],
      ),
    );
  }
}

/// Hidden folders with a "Show again" button each.
Future<void> _showHiddenFolders(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => Consumer(
    builder: (context, ref, _) {
      final folders = ref.watch(librarySettingsProvider).rules.hiddenFolders.toList()..sort();
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: listPadding(context),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
              child: Text(AppStrings.hiddenFolders, style: Theme.of(context).textTheme.titleMedium),
            ),
            for (final folder in folders)
              ListTile(
                leading: const Icon(Icons.folder_off_outlined),
                title: Text(folder.isEmpty ? AppStrings.phoneStorage : folder),
                trailing: TextButton(
                  onPressed: () => unawaited(ref.read(librarySettingsProvider.notifier).showFolder(folder)),
                  child: const Text(AppStrings.showAgain),
                ),
              ),
          ],
        ),
      );
    },
  ),
);

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.secondary, fontWeight: FontWeight.w700),
      ),
    );
  }
}
