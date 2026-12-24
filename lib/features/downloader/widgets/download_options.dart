import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../logic/advice.dart';
import '../logic/command_builder.dart';
import '../logic/download_choice.dart';
import '../logic/media_info.dart';
import '../logic/sites.dart';
import '../providers/downloader_controller.dart';
import 'downloader_words.dart';

/// Video or sound, size, list items, part of the video, more options and the command — then Download.
class DownloadOptions extends ConsumerStatefulWidget {
  const DownloadOptions({super.key, required this.onDownloaded});

  final VoidCallback onDownloaded;

  @override
  ConsumerState<DownloadOptions> createState() => _DownloadOptionsState();
}

class _DownloadOptionsState extends ConsumerState<DownloadOptions> {
  final _items = TextEditingController();
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _extra = TextEditingController();
  final _langs = TextEditingController();
  bool _part = false;
  String? _timeProblem;

  @override
  void initState() {
    super.initState();
    final c = ref.read(downloaderProvider).lookup.choice;
    _items.text = c.items;
    _extra.text = c.extra;
    _langs.text = c.subtitleLangs;
  }

  @override
  void dispose() {
    _items.dispose();
    _from.dispose();
    _to.dispose();
    _extra.dispose();
    _langs.dispose();
    super.dispose();
  }

  DownloaderController get _ctrl => ref.read(downloaderProvider.notifier);
  DownloadChoice get _choice => ref.read(downloaderProvider).lookup.choice;
  void _set(DownloadChoice c) => _ctrl.setChoice(c);

  void _readPart() {
    if (!_part) {
      _timeProblem = null;
      _set(_choice.copyWith(from: () => null, to: () => null));
      return;
    }
    final fromText = _from.text.trim();
    final toText = _to.text.trim();
    final from = fromText.isEmpty ? null : parseClock(fromText);
    final to = toText.isEmpty ? null : parseClock(toText);
    String? problem;
    if ((fromText.isNotEmpty && from == null) || (toText.isNotEmpty && to == null)) {
      problem = AppStrings.dlTimeWrong;
    } else if (from != null && to != null && to <= from) {
      problem = AppStrings.dlTimeOrder;
    }
    setState(() => _timeProblem = problem);
    _set(_choice.copyWith(from: () => problem == null ? from : null, to: () => problem == null ? to : null));
  }

  @override
  Widget build(BuildContext context) {
    final lookup = ref.watch(downloaderProvider.select((s) => s.lookup));
    final noTools = ref.watch(downloaderProvider.select((s) => s.noTools));
    final info = lookup.info!;
    final link = lookup.link!;
    final advice = lookup.advice;
    final choice = lookup.choice;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final list = info.isList;
    final itemsProblemText = list ? itemsProblem(choice.items) : null;
    final extra = checkExtraOptions(choice.extra);
    final bytes = estimateBytes(info, choice);
    final blocked = info.live == LiveState.live || info.live == LiveState.upcoming;
    final fits = fitsIn(bytes, lookup.freeBytes);
    final canDownload = !blocked && itemsProblemText == null && extra.ok && _timeProblem == null;

    String? sizeOf(DownloadChoice c) {
      final b = estimateBytes(info, c);
      return b == null ? null : sizeLabel(b);
    }

    Widget star(bool on) => on
        ? Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(Icons.star_rounded, size: 16, color: scheme.primary, semanticLabel: AppStrings.dlRecommended),
          )
        : const SizedBox.shrink();

    // A chip's words shrink (…) on a narrow phone with big text instead of running off the edge.
    Widget chipLabel(String text, bool recommended) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)),
        star(recommended),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ---- this video / whole list -----------------------------------------------------------------------------
        if (link.kind == LinkKind.videoInList) ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.movie_rounded, size: 18),
                label: const Text(AppStrings.dlThisVideo),
                selected: !choice.wholeList,
                onSelected: (_) => unawaited(_ctrl.setWholeList(false)),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.playlist_play_rounded, size: 18),
                label: Text(AppStrings.dlWholeList(list ? (info.listCount ?? info.entries.length) : null)),
                selected: choice.wholeList,
                onSelected: (_) => unawaited(_ctrl.setWholeList(true)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // ---- video / sound ---------------------------------------------------------------------------------------
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final (kind, icon, label) in const [
              (SaveKind.video, Icons.movie_rounded, AppStrings.dlVideo),
              (SaveKind.audio, Icons.music_note_rounded, AppStrings.dlSound),
            ])
              ChoiceChip(
                avatar: Icon(icon, size: 18),
                label: chipLabel(label, advice?.choice.kind == kind),
                selected: choice.kind == kind,
                onSelected: (_) => _set(choice.copyWith(kind: kind)),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        // ---- size ------------------------------------------------------------------------------------------------
        if (choice.kind == SaveKind.video) ...[
          Text(AppStrings.dlPicture, style: theme.textTheme.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final q in info.offeredQualities)
                ChoiceChip(
                  label: chipLabel(
                    [q.label, ?sizeOf(choice.copyWith(quality: q))].join(' · '),
                    advice?.choice.quality == q && advice?.choice.kind == SaveKind.video,
                  ),
                  selected: choice.quality == q,
                  onSelected: (_) => _set(choice.copyWith(quality: q)),
                ),
            ],
          ),
        ] else if (noTools) ...[
          Text(AppStrings.dlNoTools, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.sm),
        ] else ...[
          Text(AppStrings.dlSoundFormat, style: theme.textTheme.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final f in AudioFormat.values)
                ChoiceChip(
                  label: Text(f.label),
                  selected: choice.audioFormat == f,
                  onSelected: (_) => _set(choice.copyWith(audioFormat: f)),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(AppStrings.dlSoundSize, style: theme.textTheme.labelLarge),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final s in AudioSize.values)
                ChoiceChip(
                  label: Text([s.label, ?sizeOf(choice.copyWith(audioSize: s))].join(' · ')),
                  selected: choice.audioSize == s,
                  onSelected: (_) => _set(choice.copyWith(audioSize: s)),
                ),
            ],
          ),
        ],

        // ---- why ---------------------------------------------------------------------------------------------------
        if (advice != null && advice.reasons.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final r in advice.reasons)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isWarning(r) ? Icons.warning_amber_rounded : Icons.lightbulb_outline_rounded,
                    size: 16,
                    color: isWarning(r) ? scheme.error : scheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text(reasonText(r), style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
        ],
        if (!fits && !(advice?.reasons.contains(AdviceReason.noSpace) ?? false))
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(AppStrings.dlWhyNoSpace, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
          ),

        // ---- which items / which part --------------------------------------------------------------------------------
        if (list) ...[
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _items,
            keyboardType: TextInputType.text,
            decoration: InputDecoration(
              labelText: AppStrings.dlItems,
              hintText: AppStrings.dlItemsHint,
              errorText: itemsProblemText,
              prefixIcon: const Icon(Icons.format_list_numbered_rounded),
            ),
            onChanged: (v) => _set(choice.copyWith(items: v)),
          ),
        ] else if (!noTools) ...[
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _part,
            title: const Text(AppStrings.dlPart),
            secondary: const Icon(Icons.content_cut_rounded),
            onChanged: (v) {
              setState(() => _part = v);
              _readPart();
            },
          ),
          if (_part)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _from,
                    keyboardType: TextInputType.datetime,
                    decoration: InputDecoration(
                      labelText: AppStrings.dlFrom,
                      hintText: '0:00',
                      errorText: _timeProblem,
                      errorMaxLines: 2,
                    ),
                    onChanged: (_) => _readPart(),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: TextField(
                    controller: _to,
                    keyboardType: TextInputType.datetime,
                    decoration: InputDecoration(
                      labelText: AppStrings.dlTo,
                      hintText: info.duration == null ? AppStrings.dlTimeHint : lengthText(info.duration),
                    ),
                    onChanged: (_) => _readPart(),
                  ),
                ),
              ],
            ),
        ],

        // ---- more options ------------------------------------------------------------------------------------------
        const SizedBox(height: AppSpacing.sm),
        Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            leading: const Icon(Icons.tune_rounded),
            title: const Text(AppStrings.dlMore),
            childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (choice.kind == SaveKind.video) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: choice.phoneFriendly,
                  title: const Text(AppStrings.dlPhoneFriendly),
                  subtitle: const Text(AppStrings.dlPhoneFriendlySub),
                  onChanged: (v) => _set(choice.copyWith(phoneFriendly: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: choice.subtitles == Subtitles.auto,
                  title: const Text(AppStrings.dlSubtitles),
                  subtitle: const Text(AppStrings.dlSubtitlesSub),
                  onChanged: (v) => _set(choice.copyWith(subtitles: v ? Subtitles.auto : Subtitles.off)),
                ),
                if (choice.subtitles == Subtitles.auto)
                  TextField(
                    controller: _langs,
                    decoration: const InputDecoration(labelText: AppStrings.dlSubtitleLangs),
                    onChanged: (v) => _set(choice.copyWith(subtitleLangs: _langList(v))),
                  ),
              ] else
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: choice.coverPicture,
                  title: const Text(AppStrings.dlCover),
                  onChanged: (v) => _set(choice.copyWith(coverPicture: v)),
                ),
              const SizedBox(height: AppSpacing.sm),
              Text(AppStrings.dlSpeedLimit, style: theme.textTheme.labelLarge),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final kb in const [0, 100, 300, 1000])
                    ChoiceChip(
                      label: Text(kb == 0 ? AppStrings.dlNoLimit : AppStrings.dlKbs(kb)),
                      selected: choice.speedLimitKb == kb,
                      onSelected: (_) => _set(choice.copyWith(speedLimitKb: kb)),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(AppStrings.dlNames, style: theme.textTheme.labelLarge),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  ChoiceChip(
                    label: const Text(AppStrings.dlShortNames),
                    selected: choice.nameStyle == NameStyle.short,
                    onSelected: (_) => _set(choice.copyWith(nameStyle: NameStyle.short)),
                  ),
                  ChoiceChip(
                    label: const Text(AppStrings.dlFullNames),
                    selected: choice.nameStyle == NameStyle.full,
                    onSelected: (_) => _set(choice.copyWith(nameStyle: NameStyle.full)),
                  ),
                ],
              ),
            ],
          ),
        ),

        // ---- advanced: the command ----------------------------------------------------------------------------------
        const SizedBox(height: AppSpacing.sm),
        Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            leading: const Icon(Icons.terminal_rounded),
            title: const Text(AppStrings.dlAdvanced),
            childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _extra,
                decoration: InputDecoration(
                  labelText: AppStrings.dlExtra,
                  hintText: AppStrings.dlExtraHint,
                  errorText: extra.refused.isNotEmpty ? AppStrings.dlRefused(extra.refused) : extra.problem,
                  errorMaxLines: 3,
                ),
                style: const TextStyle(fontFamily: 'monospace'),
                onChanged: (v) => _set(choice.copyWith(extra: v)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(AppStrings.dlCommand, style: theme.textTheme.labelLarge),
              const SizedBox(height: AppSpacing.xs),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppSpacing.sm),
                ),
                child: SelectableText(
                  _ctrl.previewCommand() ?? '',
                  key: const Key('dl-command'),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    unawaited(Clipboard.setData(ClipboardData(text: _ctrl.previewCommand() ?? '')));
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(AppStrings.dlCopied)));
                  },
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text(AppStrings.dlCopy),
                ),
              ),
            ],
          ),
        ),

        // ---- download --------------------------------------------------------------------------------------------
        const SizedBox(height: AppSpacing.md),
        Text(AppStrings.dlRightsNote, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: AppSpacing.touchTarget + 4,
          child: FilledButton.icon(
            key: const Key('dl-download'),
            onPressed: canDownload
                ? () {
                    if (_ctrl.download()) widget.onDownloaded();
                  }
                : null,
            icon: const Icon(Icons.download_rounded),
            label: Text(bytes == null ? AppStrings.dlDownload : AppStrings.dlDownloadSize(sizeLabel(bytes))),
          ),
        ),
      ],
    );
  }

  /// "en, fr yo" → "en.*,fr.*,yo.*" (yt-dlp language list).
  static String _langList(String text) {
    final langs = text
        .split(RegExp(r'[\s,;]+'))
        .map((l) => l.trim())
        .where((l) => RegExp(r'^[A-Za-z][A-Za-z.*-]{0,15}$').hasMatch(l))
        .map((l) => l.contains('*') || l.contains('.') ? l : '$l.*')
        .toList();
    return langs.isEmpty ? 'en.*,en' : langs.join(',');
  }
}
