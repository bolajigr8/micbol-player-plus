import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../widgets/empty_state.dart';
import '../data/library_rules.dart';
import '../providers/library_providers.dart';

/// Room under a list so the floating tab dock never covers the last item.
EdgeInsets listPadding(BuildContext context) =>
    EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.md);

/// Handles the in-between states every library list has: still looking, nothing found, read failed.
/// [builder] gets the items once there is something to show. Pull down to read the phone again.
class LibraryListBody<T> extends ConsumerWidget {
  const LibraryListBody({
    super.key,
    required this.kind,
    required this.items,
    required this.builder,
    this.emptyIcon,
    this.emptyTitle,
    this.emptyBody,
  });

  final MediaKind kind;
  final AsyncValue<List<T>> items;
  final Widget Function(BuildContext context, List<T> items) builder;

  /// Overrides for the "nothing here" message (e.g. Playlists).
  final IconData? emptyIcon;
  final String? emptyTitle;
  final String? emptyBody;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(librarySyncProvider(kind));
    final audio = kind == MediaKind.audio;
    final list = items.value;
    final syncer = ref.read(librarySyncProvider(kind).notifier);
    Future<void> refresh() => syncer.refresh();

    Widget scrollable(Widget child) => RefreshIndicator(
      onRefresh: refresh,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: child,
          ),
        ),
      ),
    );

    if (list == null || (list.isEmpty && !sync.scannedOnce && sync.errorCode == null)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppSpacing.md),
            Text(audio ? AppStrings.lookingForMusic : AppStrings.lookingForVideos),
          ],
        ),
      );
    }
    if (list.isEmpty && sync.errorCode != null) {
      return scrollable(
        EmptyState(
          icon: Icons.error_outline_rounded,
          title: AppStrings.readFailedTitle,
          message: AppStrings.readFailedBody,
          actions: [FilledButton(onPressed: () => unawaited(refresh()), child: const Text(AppStrings.tryAgain))],
        ),
      );
    }
    if (list.isEmpty) {
      final hidden = ref.watch(hiddenCountProvider(kind));
      final body = emptyBody ?? (audio ? AppStrings.noMusicBody : AppStrings.noVideosBody);
      return scrollable(
        EmptyState(
          icon: emptyIcon ?? (audio ? Icons.library_music_outlined : Icons.video_library_outlined),
          title: emptyTitle ?? (audio ? AppStrings.noMusicTitle : AppStrings.noVideosTitle),
          message: hidden > 0 && emptyBody == null ? '$body\n\n${AppStrings.someHidden}' : body,
        ),
      );
    }
    return RefreshIndicator(onRefresh: refresh, child: builder(context, list));
  }
}

/// "123 songs" on the left, "Name ↑" sort button on the right.
class SortBar extends ConsumerWidget {
  const SortBar({super.key, required this.kind, required this.label});

  final MediaKind kind;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(librarySettingsProvider).sortFor(kind);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.xs, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          TextButton.icon(
            onPressed: () => unawaited(showSortSheet(context, ref, kind)),
            icon: Icon(order.descending ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 18),
            label: Text(sortName(order.field)),
          ),
        ],
      ),
    );
  }
}

String sortName(SortField field) => switch (field) {
  SortField.name => AppStrings.sortName,
  SortField.dateAdded => AppStrings.sortDateAdded,
  SortField.duration => AppStrings.sortLength,
  SortField.size => AppStrings.sortSize,
};

/// Bottom sheet: pick the order. Tapping the current choice again reverses it.
Future<void> showSortSheet(BuildContext context, WidgetRef ref, MediaKind kind) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final order = ref.watch(librarySettingsProvider).sortFor(kind);
        final notifier = ref.read(librarySettingsProvider.notifier);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                child: Text(AppStrings.sortBy, style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final field in SortField.values)
                ListTile(
                  title: Text(sortName(field)),
                  selected: order.field == field,
                  trailing: order.field == field
                      ? Icon(order.descending ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded)
                      : null,
                  onTap: () => unawaited(
                    notifier.setSort(
                      kind,
                      SortOrder(
                        field,
                        // New choice: names A→Z, everything else newest/longest/biggest first.
                        descending: order.field == field ? !order.descending : field != SortField.name,
                      ),
                    ),
                  ),
                ),
              SwitchListTile(
                title: const Text(AppStrings.sortReverse),
                value: order.descending,
                onChanged: (v) => unawaited(notifier.setSort(kind, SortOrder(order.field, descending: v))),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        );
      },
    ),
  );
}
