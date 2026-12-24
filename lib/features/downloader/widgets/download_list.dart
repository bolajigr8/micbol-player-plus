import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/queue_item.dart';
import '../../library/providers/media_opener.dart';
import '../../player/providers/player_controller.dart';
import '../logic/download_choice.dart';
import '../logic/failure.dart';
import '../providers/downloader_controller.dart';
import '../screens/downloader_screen.dart';
import 'downloader_words.dart';

/// Running, waiting and finished downloads (also from earlier days).
class DownloadList extends ConsumerWidget {
  const DownloadList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(downloaderProvider.select((s) => s.jobs));
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(AppStrings.dlDownloads, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: AppSpacing.sm),
        if (jobs.isEmpty)
          Text(
            AppStrings.dlEmpty,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          )
        else
          for (final job in jobs) _JobTile(job: job),
      ],
    );
  }
}

class _JobTile extends ConsumerWidget {
  const _JobTile({required this.job});

  final DownloadJob job;

  void _play(BuildContext context, WidgetRef ref) {
    final files = job.saved;
    if (files.isEmpty) return;
    final items = [for (final f in files) QueueItem(uri: f.uri, title: _withoutExtension(f.name), isVideo: !f.isAudio)];
    if (!files.first.isAudio) {
      ref.read(mediaOpenerProvider).playVideos(context, [
        for (final i in items)
          if (i.isVideo) i,
      ], 0);
    } else {
      unawaited(
        ref.read(playerControllerProvider.notifier).playItems([
          for (final i in items)
            if (!i.isVideo) i,
        ], 0),
      );
    }
  }

  static String _withoutExtension(String name) {
    final dot = name.lastIndexOf('.');
    var t = dot > 0 ? name.substring(0, dot) : name;
    // "Title [abc123]" → "Title"
    t = t.replaceFirst(RegExp(r'\s*\[[A-Za-z0-9_-]{5,}\]$'), '');
    return t;
  }

  String _status() {
    switch (job.status) {
      case JobStatus.queued:
        return AppStrings.dlQueued;
      case JobStatus.waiting:
        return AppStrings.dlWaiting;
      case JobStatus.running:
        final parts = <String>[
          '${(job.progress * 100).floor()}%',
          if (job.items > 1 && job.item > 0) AppStrings.dlItemOf(job.item, job.items),
          if (job.speed != null) job.speed!.replaceAll('iB', 'B'),
          if (job.eta != null && job.eta! > 0) AppStrings.dlLeft(lengthText(job.eta!.toDouble())),
          if (job.round > 0) AppStrings.dlTry(job.round),
        ];
        return parts.join(' · ');
      case JobStatus.done:
        return job.saved.length > 1 ? AppStrings.dlSavedCount(job.saved.length) : AppStrings.dlDone;
      case JobStatus.partly:
        return AppStrings.dlPartly(job.saved.length);
      case JobStatus.cancelled:
        return job.saved.isEmpty
            ? AppStrings.dlStopped
            : '${AppStrings.dlStopped} · ${AppStrings.dlSavedCount(job.saved.length)}';
      case JobStatus.failed:
        return job.failure == null ? AppStrings.dlFailed : failureText(job.failure!);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(downloaderProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = job.status == JobStatus.failed;
    final canRetry =
        !job.active &&
        job.status != JobStatus.done &&
        (job.failure == null ||
            !job.failure!.isFinal ||
            job.failure == FailureKind.cancelled ||
            job.failure == FailureKind.storageFull);
    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: job.saved.isNotEmpty ? () => _play(context, ref) : null,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.sm),
                    child: SizedBox(
                      width: 72,
                      height: 44,
                      child: WebThumb(
                        url: job.thumbnail,
                        list: job.folder != null,
                        audio: job.choice.kind == SaveKind.audio,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          job.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${job.siteName} · ${job.summary}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _status(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: failed ? scheme.error : (job.status == JobStatus.done ? scheme.primary : null),
                          ),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      switch (v) {
                        case 'stop':
                          unawaited(ctrl.cancel(job.id));
                        case 'retry':
                          ctrl.retry(job.id);
                        case 'play':
                          _play(context, ref);
                        case 'details':
                          showDetails(context, job.detail ?? '');
                        case 'remove':
                          ctrl.remove(job.id);
                      }
                    },
                    itemBuilder: (_) => [
                      if (job.active) const PopupMenuItem(value: 'stop', child: Text(AppStrings.dlStop)),
                      if (job.saved.isNotEmpty) const PopupMenuItem(value: 'play', child: Text(AppStrings.dlPlay)),
                      if (canRetry) const PopupMenuItem(value: 'retry', child: Text(AppStrings.dlRetry)),
                      if (job.detail != null) const PopupMenuItem(value: 'details', child: Text(AppStrings.dlDetails)),
                      if (!job.active) const PopupMenuItem(value: 'remove', child: Text(AppStrings.dlRemove)),
                    ],
                  ),
                ],
              ),
              if (job.active) ...[
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: LinearProgressIndicator(
                        value: job.status == JobStatus.running && job.progress > 0 ? job.progress : null,
                      ),
                    ),
                    IconButton(
                      tooltip: AppStrings.dlStop,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.stop_circle_outlined),
                      onPressed: () => unawaited(ctrl.cancel(job.id)),
                    ),
                  ],
                ),
              ] else if (canRetry || job.saved.isNotEmpty)
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.xs,
                  children: [
                    if (job.saved.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => _play(context, ref),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text(AppStrings.dlPlay),
                      ),
                    if (canRetry)
                      TextButton.icon(
                        onPressed: () => ctrl.retry(job.id),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text(AppStrings.dlRetry),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
