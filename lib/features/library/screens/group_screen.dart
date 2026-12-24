import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../widgets/empty_state.dart';
import '../data/library_rules.dart';
import '../providers/library_providers.dart';
import 'music_screen.dart';

/// The files of one folder, album or artist (Music), or one video folder (Videos).
class GroupScreen extends ConsumerWidget {
  const GroupScreen({super.key, required this.kind, required this.type, required this.groupKey});

  final MediaKind kind;
  final GroupType type;
  final String groupKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(mediaGroupsProvider((kind, type))).value;
    final group = groups?.where((g) => g.key == groupKey).firstOrNull;
    final title = group == null || group.title.isEmpty
        ? switch (type) {
            GroupType.folder => AppStrings.phoneStorage,
            GroupType.album => AppStrings.unknownAlbum,
            GroupType.artist => AppStrings.unknownArtist,
          }
        : group.title;
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (type == GroupType.folder && group != null)
            PopupMenuButton<void>(
              tooltip: AppStrings.moreOptions,
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: () {
                    hideFolder(context, ref, groupKey);
                    Navigator.of(context).maybePop();
                  },
                  child: const Text(AppStrings.hideFolder),
                ),
              ],
            ),
        ],
      ),
      body: switch (groups) {
        null => const Center(child: CircularProgressIndicator()),
        _ when group == null => EmptyState(
          icon: Icons.folder_off_outlined,
          title: kind == MediaKind.audio ? AppStrings.noMusicTitle : AppStrings.noVideosTitle,
          message: kind == MediaKind.audio ? AppStrings.noMusicBody : AppStrings.noVideosBody,
        ),
        _ => EntryList(kind: kind, entries: group.entries),
      },
    );
  }
}
