import 'package:flutter/material.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../utils/formatters.dart';
import '../data/library_rules.dart';
import 'media_thumb.dart';

/// One song / audio file: picture, title, "artist · 4:02". [onMore] (⋮ or long-press): play next, playlists…
class SongTile extends StatelessWidget {
  const SongTile({super.key, required this.entry, required this.onTap, this.onMore});

  final MediaEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final details = [entry.artist ?? entry.folderName, if (entry.duration != null) formatDuration(entry.duration!)];
    return ListTile(
      leading: MediaThumb(uri: entry.uri, icon: Icons.music_note_rounded),
      title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details.where((d) => d.isNotEmpty).join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: onMore == null
          ? null
          : IconButton(tooltip: AppStrings.moreActions, icon: const Icon(Icons.more_vert_rounded), onPressed: onMore),
      onTap: onTap,
      onLongPress: onMore,
    );
  }
}

/// One video: 16:9 picture with the length on it, title, "size · date".
class VideoTile extends StatelessWidget {
  const VideoTile({super.key, required this.entry, required this.onTap, this.progress, this.onMore});

  final MediaEntry entry;
  final VoidCallback onTap;

  /// Where the person stopped (0–1): a thin orange bar along the bottom of the picture. Null = not started.
  final double? progress;

  /// ⋮ or long-press: play as audio, add to playlist, share, delete…
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      onLongPress: onMore,
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, onMore == null ? AppSpacing.md : 0, AppSpacing.sm),
        child: Row(
          children: [
            Stack(
              children: [
                MediaThumb(uri: entry.uri, icon: Icons.movie_outlined, width: 120, height: 68),
                if (entry.duration != null)
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        child: Text(
                          formatDuration(entry.duration!),
                          style: theme.textTheme.labelSmall?.copyWith(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                if (progress != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: Colors.black45,
                        semanticsLabel: AppStrings.watchedPart,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    '${formatSize(entry.sizeBytes)} · ${formatDate(entry.dateAdded)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (onMore != null)
              IconButton(tooltip: AppStrings.moreActions, icon: const Icon(Icons.more_vert_rounded), onPressed: onMore),
          ],
        ),
      ),
    );
  }
}

/// A folder, album or artist. Long-press (folders only) offers "Hide this folder".
class GroupTile extends StatelessWidget {
  const GroupTile({super.key, required this.group, required this.onTap, this.onHide});

  final MediaGroup group;
  final VoidCallback onTap;
  final VoidCallback? onHide;

  @override
  Widget build(BuildContext context) {
    final first = group.entries.first;
    final video = first.kind == MediaKind.video;
    final count = video ? AppStrings.videoCount(group.entries.length) : AppStrings.songCount(group.entries.length);
    final (title, icon) = switch (group.type) {
      GroupType.folder => (group.title.isEmpty ? AppStrings.phoneStorage : group.title, Icons.folder_rounded),
      GroupType.album => (group.title.isEmpty ? AppStrings.unknownAlbum : group.title, Icons.album_rounded),
      GroupType.artist => (group.title.isEmpty ? AppStrings.unknownArtist : group.title, Icons.person_rounded),
    };
    final subtitle = switch (group.type) {
      // The parent folders help tell apart two folders with the same name.
      GroupType.folder when _parentOf(group.key).isNotEmpty => '$count · ${_parentOf(group.key)}',
      GroupType.album when first.artist != null => '$count · ${first.artist}',
      _ => count,
    };
    return ListTile(
      leading: group.type == GroupType.folder && !video
          ? _IconBox(icon: icon)
          : MediaThumb(uri: group.newest.uri, icon: icon, width: video ? 72 : 48, height: 48),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: onHide == null
          ? null
          : PopupMenuButton<void>(
              tooltip: AppStrings.moreOptions,
              icon: const Icon(Icons.more_vert_rounded),
              itemBuilder: (_) => [PopupMenuItem(onTap: onHide, child: const Text(AppStrings.hideFolder))],
            ),
      onTap: onTap,
      onLongPress: onHide,
    );
  }

  static String _parentOf(String folderPath) {
    final parts = folderPath.split('/').where((p) => p.isNotEmpty).toList();
    return parts.length < 2 ? '' : parts.sublist(0, parts.length - 1).join('/');
  }
}

class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon});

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
