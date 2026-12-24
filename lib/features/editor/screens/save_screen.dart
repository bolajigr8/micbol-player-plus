import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/share_channel.dart';
import '../../../core/platform/video_window_channel.dart';
import '../../../core/services/routes.dart';
import '../../../core/services/storage_service.dart';
import '../../../utils/formatters.dart';
import '../../player/providers/player_controller.dart';
import '../data/editor_services.dart';
import '../logic/edit_list.dart';
import '../providers/editor_controller.dart';
import '../providers/save_controller.dart';
import '../widgets/ringtone_flow.dart';

/// Save the new file (S5, mock-up docs/design/mockup/Save.dc.html): name, size, WhatsApp Status → saving → saved.
class SaveScreen extends ConsumerStatefulWidget {
  const SaveScreen({super.key});

  @override
  ConsumerState<SaveScreen> createState() => _SaveScreenState();
}

class _SaveScreenState extends ConsumerState<SaveScreen> {
  late final TextEditingController _name;
  ExportQuality _quality = ExportQuality.small;
  bool _status = false;

  /// Save only the marked part. On when marks were set but nothing was kept or cut yet.
  bool _onlyMarked = false;

  @override
  void initState() {
    super.initState();
    final editor = ref.read(editorProvider);
    _name = TextEditingController(text: suggestedClipName(editor.title));
    _onlyMarked = editor.isReady && editor.hasMarkedPart && editor.edit.isUnchanged;
    final last = ref.read(storageServiceProvider).getString(StorageKey.editorQuality);
    _quality = ExportQuality.values.asNameMap()[last] ?? ExportQuality.original;
    // A long file: the fast way first, whatever was chosen for the last short clip.
    if (editor.length > const Duration(minutes: 20)) _quality = ExportQuality.original;
    if (_quality == ExportQuality.original && editor.isReady && !editor.edit.isPlain) _quality = ExportQuality.normal;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final save = ref.watch(saveProvider);
    final editor = ref.watch(editorProvider);
    return PopScope(
      canPop: save.phase != SavePhase.saving,
      child: Scaffold(
        appBar: AppBar(title: Text(save.phase == SavePhase.done ? AppStrings.saved : AppStrings.saveTitle)),
        body: !editor.isReady
            ? const SizedBox.shrink()
            : switch (save.phase) {
                SavePhase.form => _form(context, editor),
                SavePhase.saving => _Saving(
                  view: save,
                  onCancel: ref.read(saveProvider.notifier).cancel,
                  window: ref.read(videoWindowProvider),
                ),
                SavePhase.done => _Done(view: save),
                SavePhase.failed => _Failed(problem: save.problem, onRetry: ref.read(saveProvider.notifier).backToForm),
              },
      ),
    );
  }

  /// One framed choice, like the quality cards.
  Widget _choice(ThemeData theme, {required bool selected, required Widget child}) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );

  Widget _form(BuildContext context, EditorView editor) {
    final theme = Theme.of(context);
    final marked = editor.hasMarkedPart;
    final length = marked && _onlyMarked ? editor.selection : editor.length;
    final fitsStatus = length <= whatsappStatusLimit;
    final saveLength = _status && !fitsStatus ? whatsappStatusLimit : length;
    final options = [
      // Fades and volume need the sound made anew.
      if (editor.edit.isPlain) (ExportQuality.original, AppStrings.qualityOriginal, AppStrings.qualityOriginalNote),
      (ExportQuality.small, AppStrings.qualitySmall, AppStrings.qualitySmallNote),
      (ExportQuality.normal, AppStrings.qualityNormal, AppStrings.qualityNormalNote),
      (ExportQuality.high, AppStrings.qualityHigh, AppStrings.qualityHighNote),
    ];
    final list = ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Text(AppStrings.saveAsNew, style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 80,
          decoration: const InputDecoration(labelText: AppStrings.nameLabel, border: OutlineInputBorder()),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (marked) ...[
          Text(AppStrings.whatToSave, style: theme.textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          RadioGroup<bool>(
            groupValue: _onlyMarked,
            onChanged: (v) => setState(() => _onlyMarked = v ?? _onlyMarked),
            child: Column(
              children: [
                _choice(
                  theme,
                  selected: _onlyMarked,
                  child: RadioListTile<bool>(
                    value: true,
                    title: const Text(AppStrings.saveMarkedPart),
                    subtitle: Text(
                      AppStrings.markedPartNote(
                        formatDuration(editor.selStart),
                        formatDuration(editor.selEnd),
                        formatDuration(editor.selection),
                      ),
                    ),
                  ),
                ),
                _choice(
                  theme,
                  selected: !_onlyMarked,
                  child: RadioListTile<bool>(
                    value: false,
                    title: const Text(AppStrings.saveEverything),
                    subtitle: Text(AppStrings.everythingNote(formatDuration(editor.length))),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Text(AppStrings.sizeAndQuality, style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        RadioGroup<ExportQuality>(
          groupValue: _quality,
          onChanged: (q) => setState(() => _quality = q ?? _quality),
          child: Column(
            children: [
              for (final (quality, title, note) in options)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Material(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radius),
                      side: BorderSide(
                        color: quality == _quality ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                        width: quality == _quality ? 2 : 1,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: RadioListTile<ExportQuality>(
                      value: quality,
                      title: Text(title),
                      subtitle: Text(note),
                      secondary: quality == ExportQuality.original
                          ? Icon(Icons.bolt_rounded, color: theme.colorScheme.primary)
                          : Text(formatSize(quality.estimateBytes(saveLength))),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!fitsStatus)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(AppStrings.fitWhatsappStatus),
            subtitle: const Text(AppStrings.fitWhatsappStatusNote),
            value: _status,
            onChanged: (v) => setState(() => _status = v),
          ),
        const SizedBox(height: AppSpacing.sm),
        Text(AppStrings.savedWhere, style: theme.textTheme.bodySmall),
      ],
    );
    final button = FilledButton(
      onPressed: () {
        unawaited(ref.read(storageServiceProvider).setString(StorageKey.editorQuality, _quality.name));
        ref
            .read(saveProvider.notifier)
            .save(
              name: _name.text,
              quality: _quality,
              whatsappStatus: _status && !fitsStatus,
              onlyMarked: marked && _onlyMarked,
            );
      },
      child: const Text(AppStrings.save),
    );
    // Save stays in sight on small phones too.
    return Column(
      children: [
        Expanded(child: list),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.md),
            child: SizedBox(width: double.infinity, child: button),
          ),
        ),
      ],
    );
  }
}

class _Saving extends StatefulWidget {
  const _Saving({required this.view, required this.onCancel, required this.window});

  final SaveView view;
  final VoidCallback onCancel;
  final VideoWindowChannel window;

  @override
  State<_Saving> createState() => _SavingState();
}

class _SavingState extends State<_Saving> {
  /// Updates "About … left" every second.
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    unawaited(widget.window.setKeepScreenOn(on: true));
  }

  @override
  void dispose() {
    _tick.cancel();
    unawaited(widget.window.setKeepScreenOn(on: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = widget.view.timeLeft(DateTime.now());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(AppStrings.saving, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.lg),
            Text(AppStrings.percent(widget.view.progress), style: theme.textTheme.displaySmall),
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(value: widget.view.progress > 0 ? widget.view.progress : null),
            const SizedBox(height: AppSpacing.sm),
            Text(left == null ? ' ' : AppStrings.aboutLeft(_roughTime(left))),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(onPressed: widget.onCancel, child: const Text(AppStrings.cancel)),
            const SizedBox(height: AppSpacing.lg),
            Text(
              AppStrings.keepAppOpenWhileSaving,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  static String _roughTime(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '${s < 5 ? 5 : (s / 5).ceil() * 5} seconds';
    final m = (s / 60).ceil();
    return m == 1 ? '1 minute' : '$m minutes';
  }
}

class _Done extends ConsumerWidget {
  const _Done({required this.view});

  final SaveView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final result = view.result!;
    Future<void> share({required bool whatsapp}) async {
      final outcome = await ref.read(shareProvider).share(result.uri, title: view.name, whatsapp: whatsapp);
      if (!context.mounted || outcome == ShareResult.opened) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(outcome == ShareResult.noWhatsapp ? AppStrings.noWhatsapp : AppStrings.shareFailed),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Icon(Icons.check_circle_rounded, size: 64, color: theme.colorScheme.primary),
        const SizedBox(height: AppSpacing.md),
        Text(AppStrings.saved, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${view.name} · ${formatDuration(result.duration)} · ${formatSize(result.sizeBytes)}',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          result.inMusic ? AppStrings.savedWhere : AppStrings.savedWhereOld,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
        if (view.lengthIsOff) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            AppStrings.lengthIsOff(formatDuration(result.duration), formatDuration(view.expected)),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        FilledButton.icon(
          onPressed: () => share(whatsapp: true),
          icon: const Icon(Icons.send_rounded),
          label: const Text(AppStrings.shareToWhatsapp),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => share(whatsapp: false),
          icon: const Icon(Icons.share_rounded),
          label: const Text(AppStrings.share),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () {
            final item = QueueItem(uri: result.uri, title: view.name, durationMs: result.duration.inMilliseconds);
            unawaited(ref.read(playerControllerProvider.notifier).playItems([item], 0));
            final router = GoRouter.of(context)..go(AppRoutes.cut);
            unawaited(router.push(AppRoutes.player));
          },
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text(AppStrings.playIt),
        ),
        if (result.uri.startsWith('content://')) ...[
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: () => setAsRingtone(context, result.uri),
            icon: const Icon(Icons.ring_volume_rounded),
            label: const Text(AppStrings.setAsRingtone),
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        TextButton(onPressed: () => context.go(AppRoutes.cut), child: const Text(AppStrings.done)),
      ],
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.problem, required this.onRetry});

  final MakeProblem? problem;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: AppSpacing.md),
            Text(
              problem == MakeProblem.storageFull ? AppStrings.storageFull : AppStrings.saveFailed,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(onPressed: onRetry, child: const Text(AppStrings.tryAgain)),
          ],
        ),
      ),
    );
  }
}
