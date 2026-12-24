import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/services/routes.dart';
import '../../../widgets/app_header.dart';
import '../../player/data/player_rules.dart';
import '../../player/providers/player_data_providers.dart';
import '../data/library_rules.dart';
import '../providers/library_providers.dart';
import '../providers/media_opener.dart';
import '../widgets/library_gate.dart';
import '../widgets/library_list.dart';
import '../widgets/media_tiles.dart';
import '../widgets/song_actions.dart';

/// Music tab: Folders · Songs · Albums · Artists (D-08; Playlists has its own tab since phone test round 1).
/// Songs opens first.
class MusicScreen extends ConsumerWidget {
  const MusicScreen({super.key});

  static const int _songsTab = 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = canRead(ref.watch(libraryAccessProvider(MediaKind.audio)).value);
    return DefaultTabController(
      length: 4,
      initialIndex: _songsTab,
      child: Scaffold(
        appBar: AppHeader(
          title: AppStrings.tabMusic,
          actions: [
            if (allowed)
              IconButton(
                tooltip: AppStrings.search,
                icon: const Icon(Icons.search_rounded),
                onPressed: () => unawaited(context.push(AppRoutes.searchOf(MediaKind.audio.name))),
              ),
          ],
          onRefresh: allowed
              ? () => unawaited(ref.read(librarySyncProvider(MediaKind.audio).notifier).refresh())
              : null,
          bottom: allowed
              ? const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: AppStrings.tabFolders),
                    Tab(text: AppStrings.tabSongs),
                    Tab(text: AppStrings.tabAlbums),
                    Tab(text: AppStrings.tabArtists),
                  ],
                )
              : null,
        ),
        body: const LibraryGate(
          kind: MediaKind.audio,
          child: TabBarView(
            children: [
              _GroupsTab(GroupType.folder),
              _SongsTab(),
              _GroupsTab(GroupType.album),
              _GroupsTab(GroupType.artist),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongsTab extends ConsumerWidget {
  const _SongsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LibraryListBody<MediaEntry>(
      kind: MediaKind.audio,
      items: ref.watch(visibleEntriesProvider(MediaKind.audio)),
      builder: (context, songs) => EntryList(kind: MediaKind.audio, entries: songs),
    );
  }
}

/// Sort bar + songs or videos (lazy list, so 5,000 songs scroll smoothly).
class EntryList extends ConsumerWidget {
  const EntryList({super.key, required this.kind, required this.entries});

  final MediaKind kind;
  final List<MediaEntry> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = kind == MediaKind.audio;
    final opener = ref.read(mediaOpenerProvider);
    final places = audio ? const <String, Duration>{} : (ref.watch(videoPositionsProvider).value ?? const {});
    return ListView.builder(
      padding: listPadding(context),
      itemCount: entries.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return SortBar(
            kind: kind,
            label: audio ? AppStrings.songCount(entries.length) : AppStrings.videoCount(entries.length),
          );
        }
        final entry = entries[i - 1];
        void open() => opener.open(context, entry, queue: entries);
        return audio
            ? SongTile(
                entry: entry,
                onTap: open,
                onMore: () => unawaited(showSongActions(context, [QueueItem.fromEntry(entry)], title: entry.title)),
              )
            : VideoTile(
                entry: entry,
                onTap: open,
                progress: VideoResumeRules.progress(places[entry.uri], entry.duration),
                onMore: () => unawaited(showVideoActions(context, entry, entries)),
              );
      },
    );
  }
}

class _GroupsTab extends ConsumerWidget {
  const _GroupsTab(this.type);

  final GroupType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LibraryListBody<MediaGroup>(
      kind: MediaKind.audio,
      items: ref.watch(mediaGroupsProvider((MediaKind.audio, type))),
      builder: (context, groups) => GroupList(groups: groups),
    );
  }
}

/// Folders / albums / artists. Folders can be hidden with a long-press.
class GroupList extends ConsumerWidget {
  const GroupList({super.key, required this.groups});

  final List<MediaGroup> groups;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView.builder(
      padding: listPadding(context),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final group = groups[i];
        final video = group.entries.first.kind == MediaKind.video;
        return GroupTile(
          group: group,
          onTap: () {
            unawaited(
              context.push(
                video ? AppRoutes.videoFolderOf(group.key) : AppRoutes.musicGroupOf(group.type.name, group.key),
              ),
            );
          },
          onHide: group.type == GroupType.folder ? () => hideFolder(context, ref, group.key) : null,
        );
      },
    );
  }
}

void hideFolder(BuildContext context, WidgetRef ref, String folderPath) {
  unawaited(ref.read(librarySettingsProvider.notifier).hideFolder(folderPath));
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(duration: Duration(seconds: 2), content: Text(AppStrings.folderHidden)));
}
