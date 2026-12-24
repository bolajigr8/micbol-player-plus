import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/routes.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/quick_message.dart';
import '../../../widgets/text_prompt_dialog.dart';
import '../../editor/screens/editor_screen.dart';
import '../../video/providers/video_session.dart';
import '../data/player_rules.dart';
import '../providers/player_controller.dart';
import '../providers/player_data_providers.dart';

/// Opens a bottom sheet whose content scrolls when the screen is short (also used by the video screen).
Future<void> showPlayerSheet(BuildContext context, String title, Widget Function(BuildContext, WidgetRef) body) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
                child: Text(title, style: Theme.of(context).textTheme.titleMedium),
              ),
              Flexible(child: body(context, ref)),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showSpeedSheet(BuildContext context) => showPlayerSheet(context, AppStrings.speed, (context, ref) {
  final speed = ref.watch(playerControllerProvider.select((s) => s.speed));
  return ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
    children: [
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final s in playbackSpeeds)
            ChoiceChip(
              label: Text(speedLabel(s)),
              selected: s == speed,
              onSelected: (_) => unawaited(ref.read(playerControllerProvider.notifier).setSpeed(s)),
            ),
        ],
      ),
      const SizedBox(height: AppSpacing.md),
      Text(AppStrings.speedHint, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
});

Future<void> showSleepSheet(BuildContext context) => showPlayerSheet(context, AppStrings.sleepTimer, (context, ref) {
  final sleep = ref.watch(playerControllerProvider.select((s) => s.sleep));
  final player = ref.read(playerControllerProvider.notifier);
  void done(VoidCallback action) {
    action();
    Navigator.of(context).pop();
  }

  return ListView(
    shrinkWrap: true,
    children: [
      for (final m in sleepMinutes)
        ListTile(
          leading: const Icon(Icons.timer_outlined),
          title: Text(AppStrings.sleepMinutesLabel(m)),
          selected: sleep?.duration == Duration(minutes: m),
          onTap: () => done(() => player.setSleepTimer(Duration(minutes: m))),
        ),
      ListTile(
        leading: const Icon(Icons.music_off_outlined),
        title: const Text(AppStrings.sleepEndOfSong),
        selected: sleep?.endOfItem ?? false,
        onTap: () => done(player.setSleepAtEndOfItem),
      ),
      if (sleep != null)
        ListTile(
          leading: const Icon(Icons.close_rounded),
          title: const Text(AppStrings.sleepOff),
          onTap: () => done(player.cancelSleepTimer),
        ),
    ],
  );
});

Future<void> showBoostSheet(BuildContext context) => showPlayerSheet(context, AppStrings.boost, (context, ref) {
  final boost = ref.watch(playerControllerProvider.select((s) => s.boost));
  return ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
    children: [
      SegmentedButton<int>(
        showSelectedIcon: false,
        segments: [for (final p in boostLevels) ButtonSegment(value: p, label: Text(AppStrings.boostLabel(p)))],
        selected: {boost},
        onSelectionChanged: (v) => unawaited(ref.read(playerControllerProvider.notifier).setBoost(v.first)),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(AppStrings.boostHint, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
});

/// Bookmark button: adds a bookmark now (and offers a note); tapped again near that moment, removes it.
Future<void> toggleBookmark(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final player = container.read(playerControllerProvider.notifier);
  final near = await player.bookmarkNearNow();
  if (!context.mounted) return;
  if (near != null) {
    await container.read(appDatabaseProvider).deleteBookmark(near);
    if (context.mounted) showQuickMessage(context, AppStrings.bookmarkRemoved, icon: Icons.bookmark_remove_outlined);
    return;
  }
  final id = await player.addBookmark();
  if (id == null || !context.mounted) return;
  showQuickMessage(
    context,
    AppStrings.bookmarkAdded,
    icon: Icons.bookmark_added_outlined,
    actionLabel: AppStrings.addNote,
    onAction: () => unawaited(_editNote(context, id, '')),
  );
}

Future<void> _editNote(BuildContext context, int id, String current) async {
  if (!context.mounted) return; // e.g. the snackbar button was pressed after leaving the screen
  final container = ProviderScope.containerOf(context, listen: false);
  final note = await showTextPrompt(
    context,
    title: AppStrings.addNote,
    hint: AppStrings.noteHint,
    confirm: AppStrings.save,
    initial: current,
    maxLines: 3,
  );
  if (note == null) return;
  await container.read(appDatabaseProvider).updateBookmarkNote(id, note);
}

Future<void> showBookmarksSheet(BuildContext context) => showPlayerSheet(context, AppStrings.bookmarks, (context, ref) {
  final uri = ref.watch(playerControllerProvider.select((s) => s.current?.uri));
  if (uri == null) return const SizedBox.shrink();
  final marks = ref.watch(bookmarksProvider(uri)).value ?? const [];
  if (marks.isEmpty) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
      child: Text(AppStrings.noBookmarks),
    );
  }
  return ListView(
    shrinkWrap: true,
    children: [
      for (final mark in marks)
        ListTile(
          leading: Text(
            formatDuration(mark.position),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.secondary),
          ),
          title: Text(mark.note.isEmpty ? AppStrings.addNote : mark.note, maxLines: 2, overflow: TextOverflow.ellipsis),
          onTap: () {
            unawaited(ref.read(playerControllerProvider.notifier).seek(mark.position));
            Navigator.of(context).pop();
          },
          trailing: PopupMenuButton<void>(
            tooltip: AppStrings.moreActions,
            itemBuilder: (_) => [
              PopupMenuItem(
                onTap: () => unawaited(_editNote(context, mark.id, mark.note)),
                child: const Text(AppStrings.addNote),
              ),
              PopupMenuItem(
                onTap: () {
                  final s = ref.read(playerControllerProvider);
                  final item = s.current;
                  if (item == null) return;
                  final request = editorRequestFor(item, duration: s.duration, start: mark.position);
                  final router = GoRouter.of(context);
                  Navigator.of(context).pop(); // the sheet
                  unawaited(router.push(AppRoutes.editor, extra: request));
                },
                child: const Text(AppStrings.cutFromHere),
              ),
              PopupMenuItem(
                onTap: () => unawaited(ref.read(appDatabaseProvider).deleteBookmark(mark.id)),
                child: const Text(AppStrings.delete),
              ),
            ],
          ),
        ),
    ],
  );
});

Future<void> showQueueSheet(BuildContext context) => showPlayerSheet(context, AppStrings.queue, (context, ref) {
  final queue = ref.watch(playerControllerProvider.select((s) => s.queue));
  if (queue == null) return const SizedBox.shrink();
  final player = ref.read(playerControllerProvider.notifier);
  final scheme = Theme.of(context).colorScheme;
  return ReorderableListView.builder(
    shrinkWrap: true,
    buildDefaultDragHandles: false,
    itemCount: queue.length,
    // onReorderItem: [to] is already the final place.
    onReorderItem: (from, to) => unawaited(player.moveInQueue(from, to)),
    itemBuilder: (context, i) {
      final entry = queue.entries[i];
      final current = i == queue.pos;
      return ListTile(
        key: ValueKey(entry.id),
        selected: current,
        leading: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
        title: Text(
          entry.item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: current ? TextStyle(color: scheme.primary, fontWeight: FontWeight.w700) : null,
        ),
        subtitle: entry.item.artist == null ? null : Text(entry.item.artist!, maxLines: 1),
        trailing: IconButton(
          tooltip: AppStrings.removeFromQueue,
          icon: const Icon(Icons.remove_circle_outline_rounded),
          onPressed: () => unawaited(player.removeFromQueue(i)),
        ),
        onTap: () => unawaited(player.jumpTo(i)),
      );
    },
  );
});

/// A-B button / menu: 1st tap = start of the part, 2nd = end (it repeats), 3rd = off — each with a short message.
void tapAbWithMessage(BuildContext context, WidgetRef ref) {
  final ab = ref.read(playerControllerProvider).ab;
  unawaited(ref.read(playerControllerProvider.notifier).tapAb());
  final text = ab.isActive ? AppStrings.abOff : (ab.a == null ? AppStrings.abSetA : AppStrings.abOn);
  showQuickMessage(context, text, icon: Icons.repeat_rounded);
}

/// ⋮ → Jump to time: type 47:30 or 1:02:15.
Future<void> jumpToTime(BuildContext context, WidgetRef ref) async {
  final state = ref.read(playerControllerProvider);
  final typed = await showTextPrompt(
    context,
    title: AppStrings.jumpToTime,
    hint: AppStrings.jumpToTimeHint(formatDuration(state.duration)),
    confirm: AppStrings.go,
  );
  if (typed == null || !context.mounted) return;
  final to = parseTypedTime(typed);
  if (to == null || (state.duration > Duration.zero && to > state.duration)) {
    showQuickMessage(context, AppStrings.timeNotInFile);
    return;
  }
  await ref.read(playerControllerProvider.notifier).seek(to);
}

/// ⋮ → Save the queue as a playlist.
Future<void> saveQueueAsPlaylist(BuildContext context, WidgetRef ref) async {
  final queue = ref.read(playerControllerProvider).queue;
  if (queue == null) return;
  final name = await showTextPrompt(
    context,
    title: AppStrings.saveQueue,
    hint: AppStrings.playlistName,
    confirm: AppStrings.save,
    maxLength: 60,
  );
  if (name == null || name.isEmpty) return;
  final db = ref.read(appDatabaseProvider);
  final id = await db.createPlaylist(name);
  await db.addToPlaylist(id, [for (final e in queue.entries) e.item]);
  if (context.mounted) showQuickMessage(context, AppStrings.addedToPlaylist(name), icon: Icons.playlist_add_check);
}

/// A video playing as audio (Now playing ⋮ → Back to video): the video screen continues from the same second.
Future<void> backToVideo(BuildContext context, WidgetRef ref) async {
  final state = ref.read(playerControllerProvider);
  final queue = state.queue;
  final item = state.current;
  if (queue == null || item == null) return;
  final position = ref.read(playerPositionProvider).value ?? Duration.zero;
  final videos = [
    for (final e in queue.entries)
      if (e.item.isVideo) e.item,
  ];
  final index = videos.indexWhere((v) => v.uri == item.uri);
  await ref.read(playerControllerProvider.notifier).stop();
  if (!context.mounted) return;
  unawaited(ref.read(videoSessionProvider.notifier).start(videos, index < 0 ? 0 : index, startAt: position));
  final router = GoRouter.of(context);
  Navigator.of(context).maybePop();
  unawaited(router.push(AppRoutes.video));
}
