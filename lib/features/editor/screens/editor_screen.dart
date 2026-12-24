import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/routes.dart';
import '../../../core/services/screen_rotation.dart';
import '../../../utils/formatters.dart';
import '../../library/screens/choose_file_screen.dart';
import '../logic/edit_list.dart';
import '../providers/editor_controller.dart';
import '../widgets/wave_view.dart';

/// Opens the editor for [request] (from anywhere in the app).
void openEditor(BuildContext context, EditorRequest request) {
  unawaited(GoRouter.of(context).push(AppRoutes.editor, extra: request));
}

/// The editor request for a song / video of the player, optionally with a first selection.
EditorRequest editorRequestFor(QueueItem item, {Duration? duration, Duration? start, Duration? end}) => EditorRequest(
  uri: item.uri,
  title: item.title,
  duration: item.duration ?? (duration != null && duration > Duration.zero ? duration : null),
  isVideo: item.isVideo,
  selectStart: start,
  selectEnd: end,
);

/// The audio cutter (S5, mock-up docs/design/mockup/Cut.dc.html).
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, required this.request});

  /// Null only if Android brought the screen back without its file; then the screen just closes.
  final EditorRequest? request;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  // Taken when the screen opens: `ref` can't be used any more while the screen closes.
  late final ScreenRotation _rotation;
  Size _display = Size.zero;

  @override
  void initState() {
    super.initState();
    _rotation = ref.read(screenRotationProvider)..free(); // the editor may turn sideways (round 4)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final request = widget.request;
      if (request == null) {
        Navigator.of(context).maybePop();
        return;
      }
      unawaited(ref.read(editorProvider.notifier).open(request));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _display = displaySize(context);
  }

  @override
  void dispose() {
    _rotation.pages(_display); // back to upright
    super.dispose();
  }

  Future<void> _leave() async {
    final view = ref.read(editorProvider);
    if (view.changedSinceSave) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text(AppStrings.leaveEditorTitle),
          content: const Text(AppStrings.leaveEditorBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text(AppStrings.stay)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text(AppStrings.leave)),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    await ref.read(editorProvider.notifier).stopPreview();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _openSave() async {
    await ref.read(editorProvider.notifier).stopPreview();
    if (mounted) unawaited(context.push(AppRoutes.saveClip));
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(editorProvider);
    final c = ref.read(editorProvider.notifier);
    final theme = Theme.of(context);
    return PopScope(
      canPop: !view.changedSinceSave,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _leave,
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(AppStrings.editorTitle),
              Text(
                view.isReady
                    ? '${view.title} · ${formatDuration(view.length)} · ${AppStrings.fileStaysSafe}'
                    : view.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: AppStrings.undo,
              icon: const Icon(Icons.undo_rounded),
              onPressed: view.canUndo ? c.undo : null,
            ),
            IconButton(
              tooltip: AppStrings.redo,
              icon: const Icon(Icons.redo_rounded),
              onPressed: view.canRedo ? c.redo : null,
            ),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: FilledButton(onPressed: view.isReady ? _openSave : null, child: const Text(AppStrings.save)),
            ),
          ],
        ),
        body: switch (view.stage) {
          EditorStage.loading => const _Loading(),
          EditorStage.failed => _Failed(text: view.failure ?? AppStrings.editorCantOpen),
          EditorStage.ready => Column(
            children: [
              const Expanded(child: _EditorBody()),
              // Messages stay in sight (not at the end of the scrolling part).
              if (view.message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                  child: _MessageBar(text: view.message!, onClose: c.clearMessage),
                ),
            ],
          ),
        },
        bottomNavigationBar: view.isReady ? const _ActionBar() : null,
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(AppStrings.readingFile),
            SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.text});

  final String text;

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
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(MaterialLocalizations.of(context).backButtonTooltip),
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorBody extends ConsumerWidget {
  const _EditorBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(editorProvider);
    final c = ref.read(editorProvider.notifier);
    final theme = Theme.of(context);
    final label = theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    // Sideways (phone test round 4): the picture on the left, the controls on the right.
    final size = MediaQuery.sizeOf(context);
    final wide = size.width > size.height && size.width >= 560;
    final picture = <Widget>[
      Row(
        children: [
          Text(AppStrings.wholeFile, style: label),
          const Spacer(),
          Text(
            formatDuration(view.playhead, tenths: true),
            style: theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      const WholeStrip(),
      const SizedBox(height: AppSpacing.sm),
      const WaveView(),
      Row(
        children: [
          // Beside the zoom buttons, so nothing moves when the drawing is done.
          Expanded(
            child: view.drawing
                ? Row(
                    children: [
                      const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: Text(AppStrings.drawingSound, style: label)),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          IconButton(tooltip: AppStrings.zoomOut, icon: const Icon(Icons.zoom_out_rounded), onPressed: c.zoomOut),
          IconButton(tooltip: AppStrings.zoomIn, icon: const Icon(Icons.zoom_in_rounded), onPressed: c.zoomIn),
          IconButton(tooltip: AppStrings.showAll, icon: const Icon(Icons.fit_screen_rounded), onPressed: c.zoomAll),
        ],
      ),
    ];
    final controls = <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TimeBox(
              label: AppStrings.startTypeTime,
              value: view.selStart,
              fileLength: view.length,
              active: view.active == Marker.start,
              onFocus: () => c.setActive(Marker.start),
              onTyped: (text) => c.typed(Marker.start, text),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: TimeBox(
              label: AppStrings.endTypeTime,
              value: view.selEnd,
              fileLength: view.length,
              active: view.active == Marker.end,
              onFocus: () => c.setActive(Marker.end),
              onTyped: (text) => c.typed(Marker.end, text),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '${AppStrings.lengthLabel}  ', style: label),
                  TextSpan(text: formatDuration(view.selection, tenths: true), style: theme.textTheme.titleMedium),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Flexible(
            child: TextButton.icon(
              onPressed: c.togglePlayPart,
              icon: Icon(view.playing && view.playingPart ? Icons.pause_rounded : Icons.play_arrow_rounded),
              label: const Text(AppStrings.playThisPart, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.sm,
        children: [
          for (final (text, ms) in const [('−1 s', -1000), ('−0.1 s', -100), ('+0.1 s', 100), ('+1 s', 1000)])
            ActionChip(
              label: Text(text),
              tooltip: '${view.active == Marker.start ? 'Start' : 'End'} $text',
              onPressed: () => c.nudge(Duration(milliseconds: ms)),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.sm),
      Row(
        children: [
          Expanded(
            child: _SmallButton(text: AppStrings.startHere, onTap: () => c.markHere(Marker.start)),
          ),
          IconButton(
            tooltip: AppStrings.back10,
            icon: const Icon(Icons.replay_10_rounded),
            iconSize: 30,
            onPressed: () => c.skip(const Duration(seconds: -10)),
          ),
          IconButton.filled(
            tooltip: view.playing && !view.playingPart ? AppStrings.pause : AppStrings.play,
            iconSize: 40,
            icon: Icon(view.playing && !view.playingPart ? Icons.pause_rounded : Icons.play_arrow_rounded),
            onPressed: c.togglePlay,
          ),
          IconButton(
            tooltip: AppStrings.forward10,
            icon: const Icon(Icons.forward_10_rounded),
            iconSize: 30,
            onPressed: () => c.skip(const Duration(seconds: 10)),
          ),
          Expanded(
            child: _SmallButton(text: AppStrings.endHere, onTap: () => c.markHere(Marker.end)),
          ),
        ],
      ),
      if (view.joining) ...[
        const SizedBox(height: AppSpacing.md),
        const LinearProgressIndicator(),
        const SizedBox(height: AppSpacing.xs),
        const Text(AppStrings.readingFile, textAlign: TextAlign.center),
      ],
    ];
    const pad = EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.lg);
    if (!wide) return ListView(padding: pad, children: [...picture, ...controls]);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 11,
          child: ListView(padding: pad, children: picture),
        ),
        Expanded(
          flex: 9,
          child: ListView(padding: pad, children: controls),
        ),
      ],
    );
  }
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6)),
    onPressed: onTap,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

class _MessageBar extends StatelessWidget {
  const _MessageBar({required this.text, required this.onClose});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.only(left: AppSpacing.md),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(AppSpacing.radius),
        ),
        child: Row(
          children: [
            Expanded(child: Text(text)),
            TextButton(onPressed: onClose, child: const Text(AppStrings.ok)),
          ],
        ),
      ),
    );
  }
}

/// A Start or End box: shows the time; tap it to type one (2:27, 1:02:15, 90, with .5 for tenths).
class TimeBox extends StatefulWidget {
  const TimeBox({
    super.key,
    required this.label,
    required this.value,
    required this.fileLength,
    required this.active,
    required this.onFocus,
    required this.onTyped,
  });

  final String label;
  final Duration value;

  /// How long the file is: decides the places while typing (H:MM:SS for an hour or more).
  final Duration fileLength;
  final bool active;
  final VoidCallback onFocus;

  /// Returns false when the text wasn't a usable time (the box then shows the old time again).
  final bool Function(String text) onTyped;

  @override
  State<TimeBox> createState() => _TimeBoxState();
}

class _TimeBoxState extends State<TimeBox> {
  late final TextEditingController _text = TextEditingController(text: _shown);
  final FocusNode _focus = FocusNode();
  bool _committing = false;

  /// The person typed something since the box got focus.
  bool _edited = false;

  String get _shown => formatDuration(widget.value, tenths: true);

  String get _pattern => timePattern(widget.fileLength);

  /// Only digits, filling the places from the left; the ":" stay in place (phone test rounds 3 + 4). Nothing moves
  /// until the person taps Done or leaves the box.
  late final TextInputFormatter _digits = TextInputFormatter.withFunction((old, now) {
    _edited = true;
    final most = widget.fileLength.inHours >= 1 ? widget.fileLength.inHours : widget.fileLength.inMinutes;
    final text = fillTimeSlots(now.text, _pattern, firstMost: most);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: timeSlotsEnd(text)),
    );
  });

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        widget.onFocus();
        _edited = false;
        _text.text = timeInSlots(widget.value, _pattern);
        _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      } else {
        _commit();
      }
    });
  }

  @override
  void didUpdateWidget(TimeBox old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != _shown) _text.text = _shown;
  }

  void _commit() {
    if (_committing) return;
    _committing = true;
    try {
      if (_edited) widget.onTyped(formatDuration(durationFromDigits(_text.text)));
      _edited = false;
      _text.text = formatDuration(widget.value, tenths: true);
    } finally {
      _committing = false;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: TextInputType.number,
      inputFormatters: [_digits],
      textInputAction: TextInputAction.done,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: true,
        border: const OutlineInputBorder(),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(
            color: widget.active ? scheme.primary : scheme.outlineVariant,
            width: widget.active ? 2 : 1,
          ),
        ),
      ),
      onTap: widget.onFocus,
      onSubmitted: (_) => _focus.unfocus(),
    );
  }
}

class _ActionBar extends ConsumerWidget {
  const _ActionBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(editorProvider.notifier);
    final joining = ref.watch(editorProvider.select((v) => v.joining));
    return SafeArea(
      top: false,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Row(
            children: [
              _Action(icon: Icons.check_circle_outline_rounded, text: AppStrings.keepThisPart, onTap: c.keepPart),
              _Action(icon: Icons.content_cut_rounded, text: AppStrings.cutThisOut, onTap: c.cutPart),
              _Action(icon: Icons.graphic_eq_rounded, text: AppStrings.fade, onTap: () => showFadeSheet(context)),
              _Action(
                icon: Icons.playlist_add_rounded,
                text: AppStrings.joinAFile,
                onTap: joining ? null : () => _join(context, ref),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    await ref.read(editorProvider.notifier).stopPreview();
    if (!context.mounted) return;
    final request = await chooseFileToEdit(context, title: AppStrings.chooseFileToJoin);
    if (request != null) await ref.read(editorProvider.notifier).join(request);
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.text, required this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = onTap == null ? Theme.of(context).disabledColor : null;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color),
              const SizedBox(height: 2),
              Text(
                text,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fade in / out and the volume of the result.
Future<void> showFadeSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const _FadeSheet(),
  );
}

class _FadeSheet extends ConsumerStatefulWidget {
  const _FadeSheet();

  @override
  ConsumerState<_FadeSheet> createState() => _FadeSheetState();
}

class _FadeSheetState extends ConsumerState<_FadeSheet> {
  late int _in;
  late int _out;
  late double _volume;

  @override
  void initState() {
    super.initState();
    final edit = ref.read(editorProvider).edit;
    _in = _nearest(edit.fadeIn.inSeconds);
    _out = _nearest(edit.fadeOut.inSeconds);
    _volume = edit.volume;
  }

  static int _nearest(int s) => fadeChoicesSeconds.reduce((a, b) => (a - s).abs() <= (b - s).abs() ? a : b);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget chips<T>(List<T> values, T selected, String Function(T) name, void Function(T) pick) => Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        for (final v in values)
          ChoiceChip(label: Text(name(v)), selected: v == selected, onSelected: (_) => setState(() => pick(v))),
      ],
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppStrings.fadeAndVolume, style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.md),
            Text(AppStrings.fadeIn, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            chips<int>(fadeChoicesSeconds, _in, AppStrings.fadeSeconds, (v) => _in = v),
            const SizedBox(height: AppSpacing.md),
            Text(AppStrings.fadeOut, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            chips<int>(fadeChoicesSeconds, _out, AppStrings.fadeSeconds, (v) => _out = v),
            const SizedBox(height: AppSpacing.md),
            Text(AppStrings.volumeOfResult, style: theme.textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            chips<double>(volumeChoices, _volume, AppStrings.percent, (v) => _volume = v),
            if (_volume > 1.0) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(AppStrings.volumeNote, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  final c = ref.read(editorProvider.notifier);
                  Navigator.pop(context);
                  await c.setSound(
                    fadeIn: Duration(seconds: _in),
                    fadeOut: Duration(seconds: _out),
                    volume: _volume,
                  );
                },
                child: const Text(AppStrings.done),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
