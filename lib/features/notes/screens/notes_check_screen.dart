import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/player_records.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/share_channel.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_header.dart';
import '../../player/providers/player_controller.dart';
import '../data/voice_pack.dart';
import '../logic/notes_script.dart';
import '../providers/notes_providers.dart';
import '../widgets/notes_folders.dart';

/// The text to check, from a PDF, a text file or pasted, and the folder it goes into (phone test round 4).
class NotesDraft {
  const NotesDraft({required this.title, required this.text, this.folder});

  final String title;
  final String text;
  final NotesFolder? folder;
}

/// "Check the text": fix words, add marks, choose the voice and speed, then make the audio. While an audio is being
/// made (or just finished) this screen shows that instead. [draft] null = only show the making.
class NotesCheckScreen extends ConsumerStatefulWidget {
  const NotesCheckScreen({this.draft, super.key});

  final NotesDraft? draft;

  @override
  ConsumerState<NotesCheckScreen> createState() => _NotesCheckScreenState();
}

class _NotesCheckScreenState extends ConsumerState<NotesCheckScreen> {
  late final TextEditingController _title = TextEditingController(text: widget.draft?.title ?? '');
  late final TextEditingController _text = TextEditingController(text: widget.draft?.text ?? '');
  bool _sampling = false;
  late NotesFolder? _folder = widget.draft?.folder;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    // A finished or failed audio from before is put away when new text comes.
    if (widget.draft != null) Future.microtask(() => ref.read(notesMakerProvider.notifier).reset());
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Puts [before] (and [after]) around the selection, or at the cursor.
  void _insert(String before, [String after = '']) {
    final value = _text.value;
    final sel = value.selection.isValid ? value.selection : TextSelection.collapsed(offset: value.text.length);
    final chosen = value.text.substring(sel.start, sel.end);
    final inserted = '$before$chosen$after';
    _text.value = value.copyWith(
      text: value.text.replaceRange(sel.start, sel.end, inserted),
      selection: TextSelection.collapsed(offset: sel.start + before.length + chosen.length),
    );
  }

  Future<void> _sample() async {
    if (_sampling) return;
    setState(() => _sampling = true);
    try {
      final path = await ref.read(voiceSampleProvider(_text.text).future);
      if (!mounted) return;
      if (path == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(AppStrings.notesSampleFailed)));
        return;
      }
      final item = QueueItem(uri: path, title: AppStrings.notesSample);
      await ref.read(playerControllerProvider.notifier).playItems([item], 0);
    } finally {
      if (mounted) setState(() => _sampling = false);
    }
  }

  Future<void> _changeFolder() async {
    final folder = await chooseNotesFolder(context, ref);
    if (folder != null && mounted) setState(() => _folder = folder);
  }

  Future<void> _make() async {
    FocusScope.of(context).unfocus();
    if (_folder == null) await _changeFolder(); // every notes audio goes into a folder
    final folder = _folder;
    if (folder == null || !mounted) return;
    unawaited(
      ref
          .read(notesMakerProvider.notifier)
          .make(title: _title.text, text: _text.text, folderId: folder.id, folderName: folder.name),
    );
  }

  @override
  Widget build(BuildContext context) {
    final making = ref.watch(notesMakerProvider);
    final showForm = widget.draft != null && making.phase == NotesPhase.idle;
    return Scaffold(
      appBar: const AppHeader(title: AppStrings.notesCheckTitle),
      body: SafeArea(
        child: switch (making.phase) {
          NotesPhase.making || NotesPhase.saving => _Making(state: making),
          NotesPhase.done => _Ready(state: making),
          NotesPhase.failed when !showForm => _Problem(state: making, canEdit: widget.draft != null),
          _ => showForm || widget.draft != null ? _form(context) : const SizedBox.shrink(),
        },
      ),
    );
  }

  Widget _form(BuildContext context) {
    final theme = Theme.of(context);
    final voice = ref.watch(notesVoiceProvider);
    final speed = ref.watch(notesSpeedProvider);
    final parts = parseNotes(_text.text);
    final words = wordCount(parts);
    final pieces = words == 0 ? 1 : splitIntoParts(parts, speed: speed).length;
    final folder = _folder;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          child: ListTile(
            leading: const Icon(Icons.folder_rounded),
            title: Text(
              folder == null ? AppStrings.notesChooseFolder : AppStrings.notesInFolder(folder.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton(
              onPressed: _changeFolder,
              child: Text(folder == null ? AppStrings.choose : AppStrings.change),
            ),
            onTap: _changeFolder,
          ),
        ),
        TextField(
          controller: _title,
          decoration: const InputDecoration(labelText: AppStrings.notesNameLabel, border: OutlineInputBorder()),
          textCapitalization: TextCapitalization.sentences,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(AppStrings.notesCheckHint, style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            ActionChip(label: const Text(AppStrings.notesAddPause), onPressed: () => _insert(' [pause] ')),
            ActionChip(label: const Text(AppStrings.notesAddSlow), onPressed: () => _insert('[slow]', '[/slow]')),
            ActionChip(label: const Text(AppStrings.notesAddRepeat), onPressed: () => _insert('[repeat]', '[/repeat]')),
            ActionChip(label: const Text(AppStrings.notesAddSection), onPressed: () => _insert('\n---\n')),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _text,
          minLines: 8,
          maxLines: 16,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(hintText: AppStrings.notesPasteHint, border: OutlineInputBorder()),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          AppStrings.notesLength(formatDuration(estimateLength(parts, speed: speed)), words),
          style: theme.textTheme.bodySmall,
        ),
        if (pieces > 1) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            AppStrings.notesWillSplit(pieces),
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<NotesVoice>(
          initialValue: voice,
          decoration: const InputDecoration(labelText: AppStrings.notesVoice, border: OutlineInputBorder()),
          items: [
            for (final v in notesVoices)
              DropdownMenuItem(
                value: v,
                child: Text('${v.name} · ${v.about}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) ref.read(notesVoiceProvider.notifier).choose(v);
          },
        ),
        const SizedBox(height: AppSpacing.md),
        Text(AppStrings.notesSpeed, style: theme.textTheme.titleSmall),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            for (final s in NotesSpeed.values)
              ChoiceChip(
                label: Text('${s}x'),
                selected: s == speed,
                onSelected: (_) => ref.read(notesSpeedProvider.notifier).set(s),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          onPressed: words == 0 || _sampling ? null : _sample,
          icon: _sampling
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.play_circle_outline_rounded),
          label: Text(_sampling ? AppStrings.notesSampleMaking : AppStrings.notesSample),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          onPressed: words == 0 ? null : _make,
          icon: const Icon(Icons.record_voice_over_rounded),
          label: const Text(AppStrings.notesMake),
        ),
      ],
    );
  }
}

class _Making extends ConsumerStatefulWidget {
  const _Making({required this.state});

  final NotesMakeState state;

  @override
  ConsumerState<_Making> createState() => _MakingState();
}

class _MakingState extends ConsumerState<_Making> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  static String _roughTime(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '${s < 5 ? 5 : (s / 5).ceil() * 5} seconds';
    final m = (s / 60).ceil();
    if (m < 90) return m == 1 ? '1 minute' : '$m minutes';
    return '${(m / 60).toStringAsFixed(1)} hours';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = widget.state;
    final left = state.timeLeft(DateTime.now());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              state.phase == NotesPhase.saving ? AppStrings.notesSavingAudio : AppStrings.notesMaking,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(state.title, textAlign: TextAlign.center),
            if (state.parts > 1) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(AppStrings.notesMakingPart(state.part, state.parts), style: theme.textTheme.titleSmall),
            ],
            const SizedBox(height: AppSpacing.lg),
            Text(AppStrings.percent(state.fraction), style: theme.textTheme.displaySmall),
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(value: state.fraction > 0 ? state.fraction : null),
            const SizedBox(height: AppSpacing.sm),
            Text(left == null ? ' ' : AppStrings.aboutLeft(_roughTime(left))),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: () => ref.read(notesMakerProvider.notifier).cancel(),
              child: const Text(AppStrings.cancel),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              AppStrings.notesMakingNote,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _Ready extends ConsumerWidget {
  const _Ready({required this.state});

  final NotesMakeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final result = state.result!;
    final many = state.results.length > 1;
    Future<void> share({required bool whatsapp}) async {
      final outcome = await ref.read(shareProvider).share(result.uri, title: state.title, whatsapp: whatsapp);
      if (!context.mounted || outcome == ShareResult.opened) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(outcome == ShareResult.noWhatsapp ? AppStrings.noWhatsapp : AppStrings.shareFailed)),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(Icons.check_circle_rounded, size: 56, color: theme.colorScheme.primary),
            const SizedBox(height: AppSpacing.sm),
            Text(AppStrings.notesReady, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              many
                  ? AppStrings.notesPartsReady(
                      state.results.length,
                      formatDuration(state.resultLength),
                      state.folderName,
                    )
                  : AppStrings.notesOneReady(state.title, formatDuration(result.duration), state.folderName),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton.icon(
              onPressed: () {
                final items = [
                  for (final (i, r) in state.results.indexed)
                    QueueItem(
                      uri: r.uri,
                      title: many ? AppStrings.notesPartName(state.title, i + 1) : state.title,
                      durationMs: r.duration.inMilliseconds,
                    ),
                ];
                unawaited(ref.read(playerControllerProvider.notifier).playItems(items, 0));
                unawaited(context.push(AppRoutes.player));
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text(AppStrings.playIt),
            ),
            if (!many) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () => share(whatsapp: true),
                icon: const Icon(Icons.chat_rounded),
                label: const Text(AppStrings.shareToWhatsapp),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: () {
                ref.read(notesMakerProvider.notifier).reset();
                context.pop();
              },
              child: const Text(AppStrings.done),
            ),
          ],
        ),
      ),
    );
  }
}

class _Problem extends ConsumerWidget {
  const _Problem({required this.state, required this.canEdit});

  final NotesMakeState state;
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = switch (state.problem) {
      'nothing_to_say' => AppStrings.notesNothing,
      'no_voice' => AppStrings.notesNoVoice,
      'storage_full' => AppStrings.voiceStorageFull,
      _ => AppStrings.notesFailed,
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48),
            const SizedBox(height: AppSpacing.sm),
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () {
                ref.read(notesMakerProvider.notifier).reset();
                if (!canEdit) context.pop();
              },
              child: Text(canEdit ? AppStrings.tryAgain : AppStrings.done),
            ),
          ],
        ),
      ),
    );
  }
}
