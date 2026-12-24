import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/services/routes.dart';
import '../../../widgets/app_header.dart';
import '../../library/data/library_rules.dart';
import '../../library/providers/library_providers.dart';
import '../../library/screens/music_screen.dart';
import '../../library/widgets/library_gate.dart';
import '../../library/widgets/library_list.dart';

/// Videos tab: the phone's video folders (Camera, WhatsApp Video, Downloads …). The video player comes in S4.
class VideosScreen extends ConsumerWidget {
  const VideosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = canRead(ref.watch(libraryAccessProvider(MediaKind.video)).value);
    return Scaffold(
      appBar: AppHeader(
        title: AppStrings.tabVideos,
        actions: [
          if (allowed)
            IconButton(
              tooltip: AppStrings.search,
              icon: const Icon(Icons.search_rounded),
              onPressed: () => unawaited(context.push(AppRoutes.searchOf(MediaKind.video.name))),
            ),
        ],
        onRefresh: allowed ? () => unawaited(ref.read(librarySyncProvider(MediaKind.video).notifier).refresh()) : null,
      ),
      body: LibraryGate(
        kind: MediaKind.video,
        child: Column(
          children: [
            const LimitedAccessBanner(kind: MediaKind.video),
            Expanded(
              child: LibraryListBody<MediaGroup>(
                kind: MediaKind.video,
                items: ref
                    .watch(mediaGroupsProvider((MediaKind.video, GroupType.folder)))
                    .whenData(
                      (folders) => sortFolders(
                        folders,
                        ref.watch(videoFolderSortProvider),
                        ref.watch(videoFolderVisitsProvider),
                      ),
                    ),
                builder: (context, folders) => Column(
                  children: [
                    _FolderSortBar(count: folders.length),
                    Expanded(child: GroupList(groups: folders)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String folderSortName(FolderSort sort) => switch (sort) {
  FolderSort.recent => AppStrings.folderSortRecent,
  FolderSort.name => AppStrings.sortName,
  FolderSort.newest => AppStrings.folderSortNewest,
  FolderSort.most => AppStrings.folderSortMost,
};

/// "12 folders" on the left, the sort button on the right (phone test round 3: "rearrange the order").
class _FolderSortBar extends ConsumerWidget {
  const _FolderSortBar({required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(videoFolderSortProvider);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              AppStrings.foldersCount(count),
              style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          TextButton.icon(
            onPressed: () => unawaited(_choose(context, ref)),
            icon: const Icon(Icons.sort_rounded, size: 18),
            label: Text(folderSortName(sort)),
          ),
        ],
      ),
    );
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
        final sort = ref.watch(videoFolderSortProvider);
        return SafeArea(
          child: RadioGroup<FolderSort>(
            groupValue: sort,
            onChanged: (v) {
              if (v != null) unawaited(ref.read(videoFolderSortProvider.notifier).set(v));
              Navigator.pop(context);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
                  child: Text(AppStrings.sortBy, style: Theme.of(context).textTheme.titleMedium),
                ),
                for (final option in FolderSort.values)
                  RadioListTile<FolderSort>(value: option, title: Text(folderSortName(option))),
              ],
            ),
          ),
        );
      },
    ),
  );
}
