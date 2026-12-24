import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/deleter_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/share_channel.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/quick_message.dart';
import '../../player/providers/last_session.dart';
import '../../player/providers/player_controller.dart';
import '../../video/providers/video_session.dart';
import '../providers/library_providers.dart';

// Shared pieces of the ⋮ menus of songs and videos (phone test round 1): favourites, share, details,
// go to album / artist / folder, delete.

/// The phone's list entry for [uri], when the file is in the Music or Videos list.
MediaEntry? entryFor(WidgetRef ref, String uri, {bool video = false}) => ref
    .read(libraryEntriesProvider(video ? MediaKind.video : MediaKind.audio))
    .value
    ?.where((e) => e.uri == uri)
    .firstOrNull;

/// "Add to Favourites" / "Remove from Favourites" with a heart; updates by itself.
class FavouriteTile extends ConsumerWidget {
  const FavouriteTile({super.key, required this.item, required this.onDone});

  final QueueItem item;
  final void Function(String message) onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavourite = ref.watch(isFavouriteProvider(item.uri)).value ?? false;
    return ListTile(
      leading: Icon(isFavourite ? Icons.favorite_rounded : Icons.favorite_border_rounded),
      title: Text(isFavourite ? AppStrings.removeFromFavourites : AppStrings.addToFavourites),
      onTap: () async {
        final now = await ref.read(appDatabaseProvider).toggleFavourite(item, listName: AppStrings.favourites);
        onDone(now ? AppStrings.addedToFavourites : AppStrings.removedFromFavourites);
      },
    );
  }
}

final isFavouriteProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, uri) => ref.watch(appDatabaseProvider).watchIsFavourite(uri),
);

// The helpers below take the PAGE's context (never a sheet that is closing) and read providers through it.

/// Android's share screen for a song or video.
Future<void> shareMedia(BuildContext context, QueueItem item) async {
  final result = await ProviderScope.containerOf(
    context,
    listen: false,
  ).read(shareProvider).share(item.uri, title: item.title);
  if (result == ShareResult.failed && context.mounted) showQuickMessage(context, AppStrings.couldNotShare);
}

/// Name, length, size, type, folder, date (and picture size for videos).
Future<void> showDetails(BuildContext context, QueueItem item, MediaEntry? entry) {
  final rows = <(String, String)>[
    (AppStrings.detailName, entry?.displayName ?? item.title),
    if ((entry?.duration ?? item.duration) != null)
      (AppStrings.detailLength, formatDuration((entry?.duration ?? item.duration)!)),
    if (entry != null && entry.sizeBytes > 0) (AppStrings.detailSize, formatSize(entry.sizeBytes)),
    if (entry?.mimeType != null) (AppStrings.detailType, entry!.mimeType!),
    if (entry?.width != null && entry?.height != null) (AppStrings.detailPicture, '${entry!.width} × ${entry.height}'),
    if (item.artist != null) (AppStrings.detailArtist, item.artist!),
    if (item.album != null) (AppStrings.detailAlbum, item.album!),
    if (entry != null) (AppStrings.detailFolder, entry.folderPath.isEmpty ? AppStrings.phoneStorage : entry.folderPath),
    if (entry != null && entry.dateAddedSec > 0) (AppStrings.detailAdded, formatDate(entry.dateAdded)),
  ];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          children: [
            Text(AppStrings.details, style: theme.textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 96,
                      child: Text(
                        label,
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                    Expanded(child: SelectableText(value, style: theme.textTheme.bodyMedium)),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );
}

/// Our question first, then Android's own question. Never deletes without both (CLAUDE.md rule 3).
Future<void> deleteMedia(BuildContext context, QueueItem item) async {
  final ref = ProviderScope.containerOf(context, listen: false);
  final deleter = ref.read(deleterProvider);
  if (!await deleter.canDelete()) {
    if (context.mounted) showQuickMessage(context, AppStrings.deleteNotOnThisPhone);
    return;
  }
  if (!context.mounted) return;
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(item.isVideo ? AppStrings.deleteVideoTitle : AppStrings.deleteSongTitle),
      content: Text(AppStrings.deleteBody(item.title)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text(AppStrings.cancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text(AppStrings.delete),
        ),
      ],
    ),
  );
  if (sure != true || !context.mounted) return;

  // Let go of the file first if it is playing.
  final player = ref.read(playerControllerProvider);
  if (player.current?.uri == item.uri) await ref.read(playerControllerProvider.notifier).stop();
  final video = ref.read(videoSessionProvider);
  if (video.current?.uri == item.uri) await ref.read(videoSessionProvider.notifier).close();

  final result = await deleter.delete([item.uri]);
  if (!context.mounted) return;
  switch (result) {
    case DeleteResult.deleted:
      await ref.read(appDatabaseProvider).forgetUri(item.uri);
      ref.read(lastSessionProvider.notifier).forget(item.uri);
      unawaited(ref.read(librarySyncProvider(item.isVideo ? MediaKind.video : MediaKind.audio).notifier).refresh());
      if (context.mounted) showQuickMessage(context, AppStrings.deleted);
    case DeleteResult.cancelled:
      break; // the person said no in Android's question
    case DeleteResult.notSupported:
      showQuickMessage(context, AppStrings.deleteNotOnThisPhone);
    case DeleteResult.failed:
      showQuickMessage(context, AppStrings.couldNotDelete);
  }
}

/// Opens the folder / album / artist of [entry].
void goToFolder(BuildContext context, MediaEntry entry) => unawaited(
  context.push(
    entry.kind == MediaKind.video
        ? AppRoutes.videoFolderOf(entry.folderPath)
        : AppRoutes.musicGroupOf(GroupTypeName.folder, entry.folderPath),
  ),
);

void goToAlbum(BuildContext context, MediaEntry entry) => unawaited(
  context.push(
    AppRoutes.musicGroupOf(GroupTypeName.album, entry.album == null ? '' : (entry.albumId?.toString() ?? entry.album!)),
  ),
);

void goToArtist(BuildContext context, MediaEntry entry) =>
    unawaited(context.push(AppRoutes.musicGroupOf(GroupTypeName.artist, (entry.artist ?? '').toLowerCase())));

/// Route names of the group types (same as GroupType.name; kept here so this file needs no screen imports).
abstract final class GroupTypeName {
  static const String folder = 'folder';
  static const String album = 'album';
  static const String artist = 'artist';
}
