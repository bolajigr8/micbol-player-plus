import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../logic/failure.dart';
import '../logic/media_info.dart';
import '../logic/sites.dart';
import '../providers/downloader_controller.dart';
import '../widgets/download_list.dart';
import '../widgets/download_options.dart';
import '../widgets/downloader_words.dart';

/// MICBOL Player Plus (D-40): paste or share a link → see what it is → choose → download in the background.
class DownloaderScreen extends ConsumerStatefulWidget {
  const DownloaderScreen({super.key, this.shared});

  /// Text shared from another app (it is read at once).
  final String? shared;

  @override
  ConsumerState<DownloaderScreen> createState() => _DownloaderScreenState();
}

class _DownloaderScreenState extends ConsumerState<DownloaderScreen> {
  late final TextEditingController _link;
  final _scroll = ScrollController();
  final _downloadsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final lookup = ref.read(downloaderProvider).lookup;
    _link = TextEditingController(text: widget.shared ?? lookup.input);
    final shared = widget.shared;
    if (shared != null && shared.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(ref.read(downloaderProvider.notifier).openShared(shared));
      });
    }
  }

  @override
  void didUpdateWidget(DownloaderScreen old) {
    super.didUpdateWidget(old);
    final shared = widget.shared;
    if (shared != null && shared != old.shared) {
      _link.text = shared;
      unawaited(ref.read(downloaderProvider.notifier).openShared(shared));
    }
  }

  @override
  void dispose() {
    _link.dispose();
    _scroll.dispose();
    super.dispose();
  }

  DownloaderController get _ctrl => ref.read(downloaderProvider.notifier);

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted || text.trim().isEmpty) return;
    _link.text = text;
    _ctrl.setInput(text);
    if (ref.read(downloaderProvider).lookup.link != null) await _ctrl.lookup();
  }

  void _find() {
    FocusScope.of(context).unfocus();
    _ctrl.setInput(_link.text);
    if (ref.read(downloaderProvider).lookup.link != null) unawaited(_ctrl.lookup());
  }

  void _clear() {
    _link.clear();
    _ctrl.setInput('');
  }

  void _downloaded() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(AppStrings.dlAdded)));
    // After the next frame, when the new download is in the list: show the list from its top.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _downloadsKey.currentContext;
      if (!mounted || target == null || !target.mounted) return;
      unawaited(Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 350)));
    });
  }

  Future<void> _update() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _ctrl.updateNow();
      final updated = ref.read(downloaderProvider).updateResult;
      messenger.showSnackBar(SnackBar(content: Text(updated == true ? AppStrings.dlUpdated : AppStrings.dlUpToDate)));
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text(AppStrings.dlUpdateFailed)));
    }
  }

  void _help() => unawaited(
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.dlHowTitle),
        content: const SingleChildScrollView(child: Text('${AppStrings.dlHow}\n\n${AppStrings.dlRightsNote}')),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text(AppStrings.ok))],
      ),
    ),
  );

  void _about() => unawaited(
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.dlAboutTitle),
        content: const SingleChildScrollView(child: SelectableText(AppStrings.dlAbout)),
        actions: [
          TextButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'MICBOL Player Plus'),
            child: const Text(AppStrings.dlLicences),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text(AppStrings.ok)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(downloaderProvider);
    final lookup = state.lookup;
    final hasFinished = state.jobs.any((j) => !j.active);
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppStrings.dlTitle),
        actions: [
          IconButton(tooltip: AppStrings.dlHowTitle, icon: const Icon(Icons.help_outline_rounded), onPressed: _help),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'update') unawaited(_update());
              if (v == 'clear') _ctrl.clearFinished();
              if (v == 'about') _about();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'update',
                enabled: !state.updating,
                child: ListTile(
                  leading: const Icon(Icons.system_update_alt_rounded),
                  title: const Text(AppStrings.dlUpdate),
                  subtitle: Text(AppStrings.dlVersion(state.version)),
                ),
              ),
              if (hasFinished)
                const PopupMenuItem(
                  value: 'clear',
                  child: ListTile(leading: Icon(Icons.clear_all_rounded), title: Text(AppStrings.dlClearDone)),
                ),
              const PopupMenuItem(
                value: 'about',
                child: ListTile(leading: Icon(Icons.info_outline_rounded), title: Text(AppStrings.dlAboutTitle)),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        // Not a lazy list: every part is built, so "Download" can scroll to the Downloads section.
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _LinkCard(controller: _link, onPaste: _paste, onFind: _find, onClear: _clear),
              const SizedBox(height: AppSpacing.sm),
              const _SiteChooser(),
              if (state.updating) ...[const SizedBox(height: AppSpacing.sm), const LinearProgressIndicator()],
              const SizedBox(height: AppSpacing.md),
              if (lookup.input.trim().isNotEmpty && lookup.link == null && !lookup.busy)
                const _Note(icon: Icons.link_off_rounded, text: AppStrings.dlNoLink),
              if (lookup.busy) _Busy(phase: lookup.phase),
              if (lookup.phase == LookupPhase.failed && lookup.failure != null)
                _FailureCard(kind: lookup.failure!, detail: lookup.detail, onRetry: () => unawaited(_ctrl.lookup())),
              if (lookup.phase == LookupPhase.ready && lookup.info != null && lookup.link != null) ...[
                _InfoCard(info: lookup.info!, link: lookup.link!),
                const SizedBox(height: AppSpacing.md),
                DownloadOptions(onDownloaded: _downloaded),
              ],
              const SizedBox(height: AppSpacing.lg),
              KeyedSubtree(key: _downloadsKey, child: const DownloadList()),
            ],
          ),
        ),
      ),
    );
  }
}

class _LinkCard extends ConsumerWidget {
  const _LinkCard({required this.controller, required this.onPaste, required this.onFind, required this.onClear});

  final TextEditingController controller;
  final VoidCallback onPaste;
  final VoidCallback onFind;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = ref.watch(downloaderProvider.select((s) => s.lookup));
    final site = lookup.link?.site;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: controller,
              minLines: 1,
              maxLines: 3,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => onFind(),
              onChanged: ref.read(downloaderProvider.notifier).setInput,
              decoration: InputDecoration(
                hintText: AppStrings.dlLinkHint,
                prefixIcon: Icon(site == null ? Icons.link_rounded : Icons.check_circle_rounded),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: AppStrings.dlClear,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: onClear,
                      ),
                helperText: site?.name,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: lookup.busy ? null : onPaste,
                    icon: const Icon(Icons.content_paste_rounded),
                    label: const Text(AppStrings.dlPaste),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: lookup.busy || lookup.link == null ? null : onFind,
                    icon: const Icon(Icons.search_rounded),
                    label: const Text(AppStrings.dlFind),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Any site / YouTube / Facebook / Instagram / TikTok / X / More sites. The link decides when they differ.
class _SiteChooser extends ConsumerWidget {
  const _SiteChooser();

  Future<void> _more(BuildContext context, WidgetRef ref) async {
    final picked = await showModalBottomSheet<SiteId>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final s in [...sites, otherSite])
                ListTile(
                  leading: CircleAvatar(child: Text(s.name.characters.first)),
                  title: Text(s.name),
                  subtitle: Text(s.example, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, s.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) ref.read(downloaderProvider.notifier).chooseSite(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = ref.watch(downloaderProvider.select((s) => s.lookup));
    final chosen = lookup.chosenSite;
    final ctrl = ref.read(downloaderProvider.notifier);
    final extraChosen = chosen != SiteId.auto && !mainSites.contains(chosen);
    final detected = lookup.link?.site;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final id in [SiteId.auto, ...mainSites, if (extraChosen) chosen])
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: ChoiceChip(
                    label: Text(id == SiteId.auto ? AppStrings.dlSiteAuto : siteOf(id).name),
                    selected: chosen == id,
                    onSelected: (_) => ctrl.chooseSite(id),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.more_horiz_rounded, size: 18),
                label: const Text(AppStrings.dlMoreSites),
                onPressed: () => unawaited(_more(context, ref)),
              ),
            ],
          ),
        ),
        if (lookup.siteSwitched && detected != null)
          _Note(icon: Icons.auto_fix_high_rounded, text: AppStrings.dlSwitched(detected.name))
        else if (chosen != SiteId.auto && lookup.link == null)
          _Note(icon: Icons.info_outline_rounded, text: AppStrings.dlExample(siteOf(chosen).example)),
      ],
    );
  }
}

class _Busy extends StatelessWidget {
  const _Busy({required this.phase});

  final LookupPhase phase;

  @override
  Widget build(BuildContext context) {
    final text = switch (phase) {
      LookupPhase.preparing => AppStrings.dlPreparing,
      LookupPhase.updating => AppStrings.dlUpdating,
      LookupPhase.retrying => AppStrings.dlRetrying,
      _ => AppStrings.dlReading,
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text),
            const SizedBox(height: AppSpacing.sm),
            const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class _FailureCard extends StatelessWidget {
  const _FailureCard({required this.kind, required this.detail, required this.onRetry});

  final FailureKind kind;
  final String? detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The app's own card with a red edge: readable in light, dark and pure black (the theme has no error box colour).
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        side: BorderSide(color: scheme.error.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, color: scheme.error),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(failureText(kind))),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (!kind.isFinal || kind == FailureKind.storageFull)
                  FilledButton.tonal(onPressed: onRetry, child: const Text(AppStrings.dlRetry)),
                if (detail != null)
                  TextButton(onPressed: () => showDetails(context, detail!), child: const Text(AppStrings.dlDetails)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// yt-dlp's own message, selectable (to send to someone who can help).
void showDetails(BuildContext context, String detail) => unawaited(
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text(AppStrings.dlDetails),
      content: SingleChildScrollView(
        child: SelectableText(detail, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
      ),
      actions: [
        TextButton(
          onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: detail))),
          child: const Text(AppStrings.dlCopy),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text(AppStrings.ok)),
      ],
    ),
  ),
);

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.info, required this.link});

  final MediaInfo info;
  final FoundLink link;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = info.listCount ?? info.entries.length;
    final facts = [
      link.site.name,
      if (info.uploader != null) info.uploader!,
      if (info.isList) AppStrings.dlListInfo(count),
      if (!info.isList && info.duration != null) lengthText(info.duration),
      if (info.isList && info.listSeconds > 0) lengthText(info.listSeconds),
    ];
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            height: 68,
            child: WebThumb(url: info.thumbnail, list: info.isList),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    facts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The video's picture from the site (nothing is shown offline).
class WebThumb extends StatelessWidget {
  const WebThumb({super.key, required this.url, this.list = false, this.audio = false});

  final String? url;
  final bool list;
  final bool audio;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          list ? Icons.playlist_play_rounded : (audio ? Icons.music_note_rounded : Icons.ondemand_video_rounded),
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
    final u = url;
    if (u == null || !u.startsWith('http')) return fallback;
    return Image.network(
      u,
      fit: BoxFit.cover,
      cacheWidth: 240,
      errorBuilder: (_, _, _) => fallback,
      loadingBuilder: (_, child, progress) => progress == null ? child : fallback,
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}
