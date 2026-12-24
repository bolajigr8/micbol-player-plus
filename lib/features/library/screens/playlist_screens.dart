import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_header.dart';
import '../../../widgets/empty_state.dart';
import '../../player/providers/player_controller.dart';
import '../providers/media_opener.dart';
import '../providers/playlist_providers.dart';
import '../widgets/library_list.dart';
import '../widgets/media_thumb.dart';
import '../widgets/song_actions.dart';

/// The Playlists tab (phone test round 1): Favourites first, then the person's playlists of songs and videos.
class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    appBar: AppHeader(title: AppStrings.tabPlaylists),
    body: PlaylistsTab(),
  );
}

/// "New playlist" + the person's playlists.
class PlaylistsTab extends ConsumerWidget {
  const PlaylistsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(playlistsProvider).value ?? const [];
    final db = ref.read(appDatabaseProvider);
    final newButton = ListTile(
      leading: const _AddBox(),
      title: const Text(AppStrings.newPlaylist),
      onTap: () async {
        final name = await askPlaylistName(context);
        if (name != null) await db.createPlaylist(name);
      },
    );
    if (lists.isEmpty) {
      return ListView(
        padding: listPadding(context),
        children: [
          newButton,
          const EmptyState(
            icon: Icons.queue_music_rounded,
            title: AppStrings.noPlaylistsTitle,
            message: AppStrings.emptyPlaylistBody,
          ),
        ],
      );
    }
    return ListView(
      padding: listPadding(context),
      children: [
        newButton,
        for (final list in lists)
          ListTile(
            leading: _AddBox(icon: list.isFavourites ? Icons.favorite_rounded : Icons.queue_music_rounded),
            title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                AppStrings.itemCount(list.count),
                if (list.totalMs > 0) formatDuration(Duration(milliseconds: list.totalMs)),
              ].join(' · '),
            ),
            onTap: () => unawaited(context.push(AppRoutes.playlistOf(list.id))),
          ),
      ],
    );
  }
}

class _AddBox extends StatelessWidget {
  const _AddBox({this.icon = Icons.add_rounded});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, color: scheme.secondary),
    );
  }
}

/// One playlist: play all / shuffle, songs in order (drag to reorder), rename, delete.
class PlaylistScreen extends ConsumerWidget {
  const PlaylistScreen({super.key, required this.playlistId});

  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(playlistNameProvider(playlistId)).value;
    final rows = ref.watch(playlistItemsProvider(playlistId)).value ?? const <(int, QueueItem)>[];
    final db = ref.read(appDatabaseProvider);
    final player = ref.read(playerControllerProvider.notifier);
    final items = [for (final r in rows) r.$2];

    final videos = [
      for (final i in items)
        if (i.isVideo) i,
    ];
    final songs = [
      for (final i in items)
        if (!i.isVideo) i,
    ];

    // Videos open in the video player (with the playlist's other videos); songs in the music player.
    void playAt(QueueItem item) {
      if (item.isVideo) {
        return ref.read(mediaOpenerProvider).playVideos(context, videos, videos.indexOf(item));
      }
      unawaited(player.playItems(songs, songs.indexOf(item)));
    }

    Future<void> playAll({required bool shuffle}) async {
      if (items.isEmpty) return;
      if (songs.isEmpty) {
        // Only videos: the video player, from the first (or a random) one.
        return ref.read(mediaOpenerProvider).playVideos(context, videos, shuffle ? Random().nextInt(videos.length) : 0);
      }
      if (ref.read(playerControllerProvider).shuffle != shuffle) await player.toggleShuffle();
      // Mixed lists play in the music player (videos as sound, with "Back to video" in the player).
      await player.playItems(items, shuffle ? Random().nextInt(items.length) : 0);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(name ?? ''),
        actions: [
          PopupMenuButton<void>(
            tooltip: AppStrings.moreOptions,
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () async {
                  final newName = await askPlaylistName(context, initial: name ?? '');
                  if (newName != null) await db.renamePlaylist(playlistId, newName);
                },
                child: const Text(AppStrings.rename),
              ),
              PopupMenuItem(
                onTap: () async {
                  final yes = await _confirmDelete(context, name ?? '');
                  if (!yes) return;
                  await db.deletePlaylist(playlistId);
                  if (context.mounted) Navigator.of(context).maybePop();
                },
                child: const Text(AppStrings.deletePlaylist),
              ),
            ],
          ),
        ],
      ),
      body: rows.isEmpty
          ? const EmptyState(
              icon: Icons.queue_music_rounded,
              title: AppStrings.emptyPlaylistTitle,
              message: AppStrings.emptyPlaylistBody,
            )
          : ReorderableListView.builder(
              padding: listPadding(context),
              buildDefaultDragHandles: false,
              header: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => unawaited(playAll(shuffle: false)),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text(AppStrings.playAll),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(playAll(shuffle: true)),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text(AppStrings.shuffleAll),
                      ),
                    ),
                  ],
                ),
              ),
              itemCount: rows.length,
              // onReorderItem: [to] is already the final place (the moved row is not counted twice).
              onReorderItem: (from, to) {
                final ids = [for (final r in rows) r.$1];
                final moved = ids.removeAt(from);
                ids.insert(to, moved);
                unawaited(db.reorderPlaylist(ids));
              },
              itemBuilder: (context, i) {
                final (entryId, item) = rows[i];
                return ListTile(
                  key: ValueKey(entryId),
                  leading: MediaThumb(
                    uri: item.uri,
                    icon: item.isVideo ? Icons.movie_outlined : Icons.music_note_rounded,
                  ),
                  title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    [
                      item.artist ?? '',
                      if (item.duration != null) formatDuration(item.duration!),
                    ].where((t) => t.isNotEmpty).join(' · '),
                    maxLines: 1,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: AppStrings.removeFromPlaylist,
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        onPressed: () => unawaited(db.removePlaylistEntry(entryId)),
                      ),
                      ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                    ],
                  ),
                  onTap: () => playAt(item),
                );
              },
            ),
    );
  }

  static Future<bool> _confirmDelete(BuildContext context, String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(AppStrings.deletePlaylistAsk(name)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text(AppStrings.cancel)),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text(AppStrings.delete)),
        ],
      ),
    );
    return yes ?? false;
  }
}
