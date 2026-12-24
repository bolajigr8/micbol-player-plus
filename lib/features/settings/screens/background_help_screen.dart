import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../utils/formatters.dart';

/// "Keep playing when screen is off": how to stop the phone's battery saver from closing the player.
/// Steps differ a little between phones; these are the usual places.
class BackgroundHelpScreen extends ConsumerWidget {
  const BackgroundHelpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exits = ref.watch(appExitsProvider).value;
    final theme = Theme.of(context);
    Widget step(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: theme.colorScheme.secondary),
          const SizedBox(width: AppSpacing.md),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.keepPlayingTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text(AppStrings.keepPlayingIntro, style: theme.textTheme.bodyLarge),
          const SizedBox(height: AppSpacing.lg),
          step(Icons.phone_android_rounded, AppStrings.keepPlayingSamsung),
          step(Icons.phone_android_rounded, AppStrings.keepPlayingTecno),
          step(Icons.phone_android_rounded, AppStrings.keepPlayingXiaomi),
          step(Icons.phone_android_rounded, AppStrings.keepPlayingOther),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
            onPressed: () => unawaited(openAppSettings()),
            icon: const Icon(Icons.settings_outlined),
            label: const Text(AppStrings.openAppSettings),
          ),
          if (exits != null) ...[
            const SizedBox(height: AppSpacing.xl),
            Text(AppStrings.closedTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(AppStrings.closedIntro, style: theme.textTheme.bodySmall),
            if (exits.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: Text(AppStrings.closedNever),
              ),
            for (final exit in exits)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.info_outline_rounded),
                title: Text(switch (exit.reason) {
                  'crash' || 'crash_native' => AppStrings.closedCrash,
                  'not_responding' => AppStrings.closedNotResponding,
                  'low_memory' => AppStrings.closedMemory,
                  'battery' => AppStrings.closedBattery,
                  _ => AppStrings.closedOther,
                }),
                subtitle: Text(
                  AppStrings.closedDetail(
                    '${formatDate(exit.at)} ${TimeOfDay.fromDateTime(exit.at).format(context)} (${exit.reason})',
                    exit.memoryMb,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
