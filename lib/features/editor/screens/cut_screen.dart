import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/share_channel.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_header.dart';
import '../../library/screens/choose_file_screen.dart';
import '../../player/providers/player_controller.dart';
import '../providers/editor_controller.dart';
import '../widgets/ringtone_flow.dart';
import 'editor_screen.dart';

/// Files the editor saved, newest first.
final savedClipsProvider = StreamProvider<List<SavedClip>>((ref) => ref.watch(appDatabaseProvider).watchSavedClips());

/// Cut tab (S5): choose a file to cut, and "My edits".
class CutScreen extends ConsumerWidget {
  const CutScreen({super.key});

  Future<void> _choose(BuildContext context) async {
    final request = await chooseFileToEdit(context, title: AppStrings.chooseFileToCut);
    if (request != null && context.mounted) openEditor(context, request);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final clips = ref.watch(savedClipsProvider).value ?? const <SavedClip>[];
    return Scaffold(
      appBar: const AppHeader(title: AppStrings.tabCut),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.content_cut_rounded, size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: AppSpacing.sm),
                Text(AppStrings.cutEmptyTitle, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                const SizedBox(height: AppSpacing.xs),
                Text(AppStrings.cutEmptyBody, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: () => _choose(context),
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text(AppStrings.chooseFileToCut),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(AppStrings.cutTip, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                const SizedBox(height: AppSpacing.lg),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.record_voice_over_rounded),
                    title: const Text(AppStrings.notesCardTitle),
                    subtitle: const Text(AppStrings.notesCardBody),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.notes),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Text(AppStrings.myEdits, style: theme.textTheme.titleMedium),
          ),
          if (clips.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(AppStrings.myEditsEmpty, style: theme.textTheme.bodySmall),
            ),
          for (final clip in clips) SavedClipTile(clip: clip),
        ],
      ),
    );
  }
}

/// One saved file in a list (My edits, My notes audio): tap to play; ⋮ for share, WhatsApp, ringtone, edit, remove.
class SavedClipTile extends ConsumerWidget {
  const SavedClipTile({required this.clip, this.number, this.onPlay, super.key});

  final SavedClip clip;

  /// Its number in a notes folder (shown instead of the icon).
  final int? number;

  /// Play from here (a notes folder plays on to the next audio); null = only this one.
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void play() {
      if (onPlay != null) return onPlay!();
      final item = QueueItem(uri: clip.uri, title: clip.name, durationMs: clip.duration.inMilliseconds);
      unawaited(ref.read(playerControllerProvider.notifier).playItems([item], 0));
      unawaited(context.push(AppRoutes.player));
    }

    Future<void> share({required bool whatsapp}) async {
      final outcome = await ref.read(shareProvider).share(clip.uri, title: clip.name, whatsapp: whatsapp);
      if (!context.mounted || outcome == ShareResult.opened) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(outcome == ShareResult.noWhatsapp ? AppStrings.noWhatsapp : AppStrings.shareFailed),
        ),
      );
    }

    return ListTile(
      leading: CircleAvatar(
        child: number != null
            ? Text('$number')
            : Icon(clip.isNotes ? Icons.record_voice_over_rounded : Icons.music_note_rounded),
      ),
      title: Text(clip.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${formatDuration(clip.duration)} · ${formatSize(clip.sizeBytes)} · ${formatDate(clip.createdAt)}',
      ),
      onTap: play,
      trailing: PopupMenuButton<String>(
        tooltip: AppStrings.moreOptions,
        icon: const Icon(Icons.more_vert_rounded),
        onSelected: (choice) async {
          switch (choice) {
            case 'play':
              play();
            case 'whatsapp':
              await share(whatsapp: true);
            case 'share':
              await share(whatsapp: false);
            case 'ringtone':
              await setAsRingtone(context, clip.uri);
            case 'edit':
              openEditor(context, EditorRequest(uri: clip.uri, title: clip.name, duration: clip.duration));
            case 'remove':
              await ref.read(appDatabaseProvider).removeSavedClip(clip.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(duration: Duration(seconds: 2), content: Text(AppStrings.removeFromListNote)),
                );
              }
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'play', child: Text(AppStrings.playIt)),
          const PopupMenuItem(value: 'whatsapp', child: Text(AppStrings.shareToWhatsapp)),
          const PopupMenuItem(value: 'share', child: Text(AppStrings.share)),
          if (clip.uri.startsWith('content://'))
            const PopupMenuItem(value: 'ringtone', child: Text(AppStrings.setAsRingtone)),
          const PopupMenuItem(value: 'edit', child: Text(AppStrings.editAgain)),
          const PopupMenuItem(value: 'remove', child: Text(AppStrings.removeFromList)),
        ],
      ),
    );
  }
}
