import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../core/platform/file_picker_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../data/notes_reader.dart';
import '../providers/notes_providers.dart';
import '../screens/notes_check_screen.dart';

/// Notes folders (phone test round 4): every notes audio lives in a folder (a topic or series), numbered 1, 2, 3 …

/// Asks for a folder name; returns the new folder (null = cancelled).
Future<NotesFolder?> newNotesFolder(BuildContext context, WidgetRef ref) async {
  final name = await askFolderName(context, title: AppStrings.notesNewFolder);
  if (name == null) return null;
  final db = ref.read(appDatabaseProvider);
  final id = await db.addNotesFolder(name);
  return await db.notesFolderById(id) ?? NotesFolder(id: id, name: name, count: 0, length: Duration.zero);
}

/// A small dialog with one name field. Returns the trimmed name (null = cancelled or empty).
Future<String?> askFolderName(BuildContext context, {required String title, String initial = ''}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _FolderNameDialog(title: title, initial: initial),
  );
  final clean = name?.trim() ?? '';
  return clean.isEmpty ? null : clean;
}

/// Owns its text controller, so the field lives until the dialog has fully closed.
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.sentences,
      decoration: const InputDecoration(
        labelText: AppStrings.notesFolderName,
        hintText: AppStrings.notesFolderNameHint,
      ),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text(AppStrings.cancel)),
      FilledButton(onPressed: () => Navigator.pop(context, _name.text), child: const Text(AppStrings.notesCreate)),
    ],
  );
}

/// "Which folder?": the folders, newest first, and "New folder" at the top. Returns the chosen one.
Future<NotesFolder?> chooseNotesFolder(BuildContext context, WidgetRef ref) async {
  final choice = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _FolderSheet(),
  );
  if (choice is NotesFolder) return choice;
  if (choice == _newFolder && context.mounted) return newNotesFolder(context, ref);
  return null;
}

const Object _newFolder = Object();

class _FolderSheet extends ConsumerWidget {
  const _FolderSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final folders = ref.watch(notesFoldersProvider).value ?? const <NotesFolder>[];
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Text(AppStrings.notesChooseFolder, style: theme.textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.md, AppSpacing.sm),
            child: Text(AppStrings.notesChooseFolderHint, style: theme.textTheme.bodySmall),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(Icons.create_new_folder_rounded, color: theme.colorScheme.onPrimaryContainer),
            ),
            title: const Text(AppStrings.notesNewFolder),
            onTap: () => Navigator.pop(context, _newFolder),
          ),
          for (final folder in folders)
            ListTile(
              leading: const CircleAvatar(child: Icon(Icons.folder_rounded)),
              title: Text(folder.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(AppStrings.notesFolderInfo(folder.count, formatDuration(folder.length))),
              onTap: () => Navigator.pop(context, folder),
            ),
        ],
      ),
    );
  }
}

/// "Choose a PDF or text file" for [folder]: reads it and opens "Check the text".
Future<void> addNotesFromFile(BuildContext context, WidgetRef ref, NotesFolder folder) async {
  void say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 4), content: Text(text)));
  if (_stillMaking(context, ref)) return;
  final PickedNotes? picked;
  try {
    picked = await ref.read(filePickerProvider).pickNotes();
  } on SubtitleReadError catch (e) {
    if (context.mounted) say(e.code == 'too_big' ? AppStrings.notesTooBig : AppStrings.notesUnreadable);
    return;
  }
  if (picked == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)
    ..showSnackBar(const SnackBar(duration: Duration(minutes: 1), content: Text(AppStrings.notesReadingFile)));
  try {
    final text = await ref.read(notesReaderProvider).read(path: picked.path, isPdf: picked.isPdf);
    messenger.hideCurrentSnackBar();
    if (!context.mounted) return;
    unawaited(
      context.push(
        AppRoutes.notesCheck,
        extra: NotesDraft(title: _titleOf(picked.name), text: text, folder: folder),
      ),
    );
  } on NotesReadError catch (e) {
    messenger.hideCurrentSnackBar();
    if (!context.mounted) return;
    say(switch (e.code) {
      'no_text' => AppStrings.notesNoText,
      'locked' => AppStrings.notesLocked,
      _ => AppStrings.notesUnreadable,
    });
  }
}

/// "Paste text" for [folder].
Future<void> addNotesFromClipboard(BuildContext context, WidgetRef ref, NotesFolder folder) async {
  if (_stillMaking(context, ref)) return;
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  if (!context.mounted) return;
  unawaited(
    context.push(
      AppRoutes.notesCheck,
      extra: NotesDraft(title: '', text: data?.text ?? '', folder: folder),
    ),
  );
}

/// One audio is made at a time: while one is being made, say so and show it (the new notes would be lost).
bool _stillMaking(BuildContext context, WidgetRef ref) {
  if (!ref.read(notesMakerProvider).busy) return false;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(duration: Duration(seconds: 4), content: Text(AppStrings.notesWaitForIt)));
  unawaited(context.push(AppRoutes.notesCheck));
  return true;
}

String _titleOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return (dot > 0 ? fileName.substring(0, dot) : fileName).replaceAll('_', ' ').trim();
}
