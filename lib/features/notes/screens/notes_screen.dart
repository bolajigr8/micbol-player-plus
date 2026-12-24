import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/player_records.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_header.dart';
import '../../editor/screens/cut_screen.dart';
import '../providers/notes_providers.dart';
import '../widgets/notes_folders.dart';

/// Notes to audio (D-37): get the voice once, choose notes (PDF / text) or paste them, and the list of audio made.
class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  /// A folder first (phone test round 4), then the notes.
  Future<void> _choose() async {
    final folder = await chooseNotesFolder(context, ref);
    if (folder != null && mounted) await addNotesFromFile(context, ref, folder);
  }

  Future<void> _paste() async {
    final folder = await chooseNotesFolder(context, ref);
    if (folder != null && mounted) await addNotesFromClipboard(context, ref, folder);
  }

  Future<void> _newFolder() async {
    final folder = await newNotesFolder(context, ref);
    if (folder != null && mounted) unawaited(context.push(AppRoutes.notesFolder, extra: folder));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final voice = ref.watch(voiceSetupProvider);
    final making = ref.watch(notesMakerProvider);
    final clips = ref.watch(notesClipsProvider).value ?? const <SavedClip>[];
    final folders = ref.watch(notesFoldersProvider).value ?? const <NotesFolder>[];
    final ready = voice.status == VoiceStatus.ready;
    return Scaffold(
      appBar: const AppHeader(title: AppStrings.notesTitle),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(AppStrings.notesIntro, style: theme.textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.md),
                if (making.phase != NotesPhase.idle) ...[
                  _MakingCard(state: making),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (!ready) ...[const VoiceCard(), const SizedBox(height: AppSpacing.md)],
                FilledButton.icon(
                  onPressed: ready ? _choose : null,
                  icon: const Icon(Icons.picture_as_pdf_rounded),
                  label: const Text(AppStrings.notesChoosePdf),
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: ready ? _paste : null,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text(AppStrings.notesPasteText),
                ),
                const SizedBox(height: AppSpacing.xs),
                TextButton.icon(
                  onPressed: () => context.push(AppRoutes.notesGuide),
                  icon: const Icon(Icons.lightbulb_outline_rounded),
                  label: const Text(AppStrings.notesHowTo),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Padding(
            padding: const EdgeInsets.only(left: AppSpacing.md, right: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(child: Text(AppStrings.notesFolders, style: theme.textTheme.titleMedium)),
                TextButton.icon(
                  onPressed: _newFolder,
                  icon: const Icon(Icons.create_new_folder_rounded),
                  label: const Text(AppStrings.notesNewFolder),
                ),
              ],
            ),
          ),
          if (folders.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Text(AppStrings.notesFoldersEmpty, style: theme.textTheme.bodySmall),
            ),
          for (final folder in folders)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(Icons.folder_rounded, color: theme.colorScheme.onPrimaryContainer),
              ),
              title: Text(folder.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(AppStrings.notesFolderInfo(folder.count, formatDuration(folder.length))),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(AppRoutes.notesFolder, extra: folder),
            ),
          if (clips.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text(AppStrings.notesOtherAudio, style: theme.textTheme.titleMedium),
            ),
            for (final clip in clips) SavedClipTile(clip: clip),
          ],
          if (ready)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: TextButton(
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      content: const Text(AppStrings.voiceRemoveAsk),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text(AppStrings.cancel),
                        ),
                        TextButton(onPressed: () => Navigator.pop(context, true), child: const Text(AppStrings.remove)),
                      ],
                    ),
                  );
                  if (yes ?? false) await ref.read(voiceSetupProvider.notifier).remove();
                },
                child: const Text(AppStrings.voiceRemove),
              ),
            ),
        ],
      ),
    );
  }
}

/// "First, get the voice": the one-time download, with progress and a way to stop.
class VoiceCard extends ConsumerWidget {
  const VoiceCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final voice = ref.watch(voiceSetupProvider);
    final setup = ref.read(voiceSetupProvider.notifier);
    final downloading = voice.status == VoiceStatus.downloading;
    final problem = switch (voice.problem) {
      null => null,
      'offline' => AppStrings.voiceOffline,
      'storage_full' => AppStrings.voiceStorageFull,
      _ => AppStrings.voiceFailed,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(downloading ? AppStrings.voiceGetting : AppStrings.voiceGetTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(AppStrings.voiceGetBody, style: theme.textTheme.bodySmall),
            if (downloading || voice.received > 0) ...[
              const SizedBox(height: AppSpacing.sm),
              LinearProgressIndicator(value: voice.fraction),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${voice.received ~/ 1000000} MB of ${(voice.total / 1000000).round()} MB',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (problem != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(problem, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (voice.status == VoiceStatus.checking)
              const Center(child: CircularProgressIndicator())
            else if (downloading)
              OutlinedButton(onPressed: setup.cancel, child: const Text(AppStrings.cancel))
            else
              FilledButton.tonalIcon(
                onPressed: () async {
                  final yes = await showDialog<bool>(
                    context: context,
                    builder: (context) => AlertDialog(
                      content: const Text(AppStrings.voiceOnData),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text(AppStrings.cancel),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text(AppStrings.voiceGetNow),
                        ),
                      ],
                    ),
                  );
                  if (yes ?? false) setup.download();
                },
                icon: const Icon(Icons.download_rounded),
                label: const Text(AppStrings.voiceGet),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shown on the Notes screen while an audio is being made (or just finished): tap to see it.
class _MakingCard extends ConsumerWidget {
  const _MakingCard({required this.state});

  final NotesMakeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = switch (state.phase) {
      NotesPhase.done => AppStrings.notesReady,
      NotesPhase.failed => AppStrings.notesFailed,
      _ => AppStrings.notesMaking,
    };
    return Card(
      child: ListTile(
        leading: state.busy
            ? SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(value: state.fraction > 0 ? state.fraction : null),
              )
            : Icon(state.phase == NotesPhase.done ? Icons.check_circle_rounded : Icons.error_outline_rounded),
        title: Text(title),
        subtitle: Text(state.busy ? '${state.title} · ${AppStrings.percent(state.fraction)}' : state.title),
        onTap: () => context.push(AppRoutes.notesCheck),
      ),
    );
  }
}
