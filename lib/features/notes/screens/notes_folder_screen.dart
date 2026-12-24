import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../editor/screens/cut_screen.dart';
import '../../player/providers/player_controller.dart';
import '../providers/notes_providers.dart';
import '../widgets/notes_folders.dart';

/// One notes folder (phone test round 4): its audios in order (1, 2, 3 …), Play all, and Add notes.
class NotesFolderScreen extends ConsumerWidget {
  const NotesFolderScreen({super.key, required this.folder});

  /// Null only if Android brought the screen back without it; then the screen just closes.
  final NotesFolder? folder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final start = folder;
    if (start == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Navigator.of(context).maybePop());
      return const Scaffold();
    }
    // The name may change (Rename): read it from the live list.
    final live = (ref.watch(notesFoldersProvider).value ?? const <NotesFolder>[])
        .where((f) => f.id == start.id)
        .firstOrNull;
    final current = live ?? start;
    final clips = ref.watch(folderClipsProvider(current.id)).value ?? const <SavedClip>[];
    final ready = ref.watch(voiceSetupProvider).status == VoiceStatus.ready;
    final theme = Theme.of(context);

    void playFrom(int index) {
      final items = [
        for (final c in clips) QueueItem(uri: c.uri, title: c.name, durationMs: c.duration.inMilliseconds),
      ];
      unawaited(ref.read(playerControllerProvider.notifier).playItems(items, index));
      unawaited(context.push(AppRoutes.player));
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(current.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            tooltip: AppStrings.moreOptions,
            onSelected: (choice) async {
              final db = ref.read(appDatabaseProvider);
              if (choice == 'rename') {
                final name = await askFolderName(context, title: AppStrings.notesRenameFolder, initial: current.name);
                if (name != null) await db.renameNotesFolder(current.id, name);
              } else if (choice == 'remove') {
                final yes = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    content: const Text(AppStrings.notesRemoveFolderAsk),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text(AppStrings.cancel)),
                      TextButton(onPressed: () => Navigator.pop(context, true), child: const Text(AppStrings.remove)),
                    ],
                  ),
                );
                if (yes ?? false) {
                  await db.removeNotesFolder(current.id);
                  if (context.mounted) Navigator.of(context).maybePop();
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text(AppStrings.notesRenameFolder)),
              PopupMenuItem(value: 'remove', child: Text(AppStrings.notesRemoveFolder)),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  AppStrings.notesFolderInfo(clips.length, formatDuration(current.length)),
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: AppSpacing.md),
                if (!ready) ...[const VoiceCardLink(), const SizedBox(height: AppSpacing.md)],
                if (clips.isNotEmpty) ...[
                  FilledButton.icon(
                    onPressed: () => playFrom(0),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text(AppStrings.notesPlayAll),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Text(AppStrings.notesAddNotes, style: theme.textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: ready ? () => addNotesFromFile(context, ref, current) : null,
                        icon: const Icon(Icons.picture_as_pdf_rounded),
                        label: const Text(AppStrings.notesPdfShort, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: ready ? () => addNotesFromClipboard(context, ref, current) : null,
                        icon: const Icon(Icons.content_paste_rounded),
                        label: const Text(AppStrings.notesPasteText, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (clips.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(AppStrings.notesFolderEmpty, style: theme.textTheme.bodySmall),
            ),
          for (final (i, clip) in clips.indexed)
            SavedClipTile(clip: clip, number: clip.folderNumber ?? i + 1, onPlay: () => playFrom(i)),
        ],
      ),
    );
  }
}

/// When the voice isn't there yet: a short card that leads back to "Get the voice".
class VoiceCardLink extends StatelessWidget {
  const VoiceCardLink({super.key});

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.download_rounded),
      title: const Text(AppStrings.voiceGetTitle),
      subtitle: const Text(AppStrings.voiceGetBody),
      onTap: () => Navigator.of(context).maybePop(),
    ),
  );
}
