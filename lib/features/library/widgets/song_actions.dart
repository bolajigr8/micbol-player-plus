import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/routes.dart';
import '../../../widgets/text_prompt_dialog.dart';
import '../../editor/screens/editor_screen.dart';
import '../../editor/widgets/ringtone_flow.dart';
import '../../player/providers/player_controller.dart';
import '../../player/providers/player_data_providers.dart';
import '../../video/providers/video_session.dart';
import '../providers/playlist_providers.dart';
import 'media_actions.dart';

/// Long-press / ⋮ on a song: Play next · Add to queue · Add to playlist · Favourites · Cut · Ringtone · Share ·
/// Details · Go to album / artist / folder · Delete (one song).
Future<void> showSongActions(BuildContext context, List<QueueItem> items, {String? title}) {
  final page = context; // stays open; the sheet's own context goes away when it closes
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final player = ref.read(playerControllerProvider.notifier);
        void done(String message) {
          Navigator.of(sheetContext).pop();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(message)));
        }

        // Things that need the page under the sheet: close the sheet first, then act on [page].
        void then(void Function() action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        final one = items.length == 1 ? items.single : null;
        final entry = one == null ? null : entryFor(ref, one.uri, video: one.isVideo);

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.playlist_play_rounded),
                title: const Text(AppStrings.playNext),
                onTap: () {
                  unawaited(player.playNext(items));
                  done(AppStrings.willPlayNext);
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: const Text(AppStrings.addToQueue),
                onTap: () {
                  unawaited(player.addToQueue(items));
                  done(AppStrings.addedToQueue);
                },
              ),
              ListTile(
                leading: const Icon(Icons.playlist_add_rounded),
                title: const Text(AppStrings.addToPlaylist),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  unawaited(showAddToPlaylist(page, items));
                },
              ),
              if (items.length == 1)
                ListTile(
                  leading: const Icon(Icons.content_cut_rounded),
                  title: const Text(AppStrings.cut),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    openEditor(page, editorRequestFor(items.single));
                  },
                ),
              if (one != null) FavouriteTile(item: one, onDone: done),
              if (items.length == 1 && !items.single.isVideo && items.single.uri.startsWith('content://'))
                ListTile(
                  leading: const Icon(Icons.ring_volume_rounded),
                  title: const Text(AppStrings.setAsRingtone),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(setAsRingtone(page, items.single.uri));
                  },
                ),
              if (one != null)
                ListTile(
                  leading: const Icon(Icons.share_rounded),
                  title: const Text(AppStrings.share),
                  onTap: () => then(() => unawaited(shareMedia(page, one))),
                ),
              if (one != null)
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text(AppStrings.details),
                  onTap: () => then(() => unawaited(showDetails(page, one, entry))),
                ),
              if (entry != null && entry.album != null)
                ListTile(
                  leading: const Icon(Icons.album_outlined),
                  title: const Text(AppStrings.goToAlbum),
                  onTap: () => then(() => goToAlbum(page, entry)),
                ),
              if (entry != null && entry.artist != null)
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text(AppStrings.goToArtist),
                  onTap: () => then(() => goToArtist(page, entry)),
                ),
              if (entry != null)
                ListTile(
                  leading: const Icon(Icons.folder_open_rounded),
                  title: const Text(AppStrings.showFolder),
                  onTap: () => then(() => goToFolder(page, entry)),
                ),
              if (one != null && entry != null)
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                  title: Text(AppStrings.delete, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () => then(() => unawaited(deleteMedia(page, one))),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Long-press / ⋮ on a video: Play · Play from the start · Play as audio · Add to playlist · Favourites ·
/// Cut the sound · Share · Details · Delete.
Future<void> showVideoActions(BuildContext context, MediaEntry entry, List<MediaEntry> list) {
  final page = context; // stays open; the sheet's own context goes away when it closes
  final item = QueueItem.fromEntry(entry);
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        void then(void Function() action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        void done(String message) {
          Navigator.of(sheetContext).pop();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(message)));
        }

        final videos = [for (final e in list) QueueItem.fromEntry(e)];
        final index = list.indexWhere((e) => e.uri == entry.uri);
        final started = (ref.watch(videoPositionsProvider).value ?? const {})[entry.uri] != null;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                  child: Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (started)
                  ListTile(
                    leading: const Icon(Icons.replay_rounded),
                    title: const Text(AppStrings.playFromStart),
                    onTap: () =>
                        then(() => unawaited(_playVideoAt(page, ref, videos, index < 0 ? 0 : index, Duration.zero))),
                  ),
                ListTile(
                  leading: const Icon(Icons.headphones_rounded),
                  title: const Text(AppStrings.playAsAudio),
                  onTap: () => then(() {
                    unawaited(ref.read(playerControllerProvider.notifier).playItems(videos, index < 0 ? 0 : index));
                    unawaited(page.push(AppRoutes.player));
                  }),
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_add_rounded),
                  title: const Text(AppStrings.addToPlaylist),
                  onTap: () => then(() => unawaited(showAddToPlaylist(page, [item]))),
                ),
                FavouriteTile(item: item, onDone: done),
                ListTile(
                  leading: const Icon(Icons.content_cut_rounded),
                  title: const Text(AppStrings.cutTheSound),
                  onTap: () => then(() => openEditor(page, editorRequestFor(item))),
                ),
                ListTile(
                  leading: const Icon(Icons.share_rounded),
                  title: const Text(AppStrings.share),
                  onTap: () => then(() => unawaited(shareMedia(page, item))),
                ),
                ListTile(
                  leading: const Icon(Icons.info_outline_rounded),
                  title: const Text(AppStrings.details),
                  onTap: () => then(() => unawaited(showDetails(page, item, entry))),
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                  title: Text(AppStrings.delete, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  onTap: () => then(() => unawaited(deleteMedia(page, item))),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> _playVideoAt(BuildContext context, WidgetRef ref, List<QueueItem> videos, int index, Duration at) async {
  unawaited(ref.read(videoSessionProvider.notifier).start(videos, index, startAt: at));
  await context.push(AppRoutes.video);
}

/// Pick a playlist (or make a new one) and add [items] to it.
Future<void> showAddToPlaylist(BuildContext context, List<QueueItem> items) {
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final lists = ref.watch(playlistsProvider).value ?? const [];
        final db = ref.read(appDatabaseProvider);
        Future<void> addTo(int id, String name) async {
          await db.addToPlaylist(id, items);
          if (sheetContext.mounted) Navigator.of(sheetContext).pop();
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(duration: const Duration(seconds: 2), content: Text(AppStrings.addedToPlaylist(name))),
            );
        }

        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                  child: Text(AppStrings.addToPlaylist, style: Theme.of(context).textTheme.titleMedium),
                ),
                ListTile(
                  leading: const Icon(Icons.add_rounded),
                  title: const Text(AppStrings.newPlaylist),
                  onTap: () async {
                    final name = await askPlaylistName(context);
                    if (name == null) return;
                    final id = await db.createPlaylist(name);
                    await addTo(id, name);
                  },
                ),
                for (final list in lists)
                  ListTile(
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(list.name),
                    subtitle: Text(AppStrings.itemCount(list.count)),
                    onTap: () => unawaited(addTo(list.id, list.name)),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Asks for a playlist name. Null = cancelled or empty.
Future<String?> askPlaylistName(BuildContext context, {String initial = ''}) async {
  final name = await showTextPrompt(
    context,
    title: initial.isEmpty ? AppStrings.newPlaylist : AppStrings.rename,
    hint: AppStrings.playlistName,
    confirm: initial.isEmpty ? AppStrings.create : AppStrings.save,
    initial: initial,
    maxLength: 60,
  );
  return (name == null || name.isEmpty) ? null : name;
}
