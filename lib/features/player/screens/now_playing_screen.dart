import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/quick_message.dart';
import '../../editor/screens/editor_screen.dart';
import '../../library/widgets/media_actions.dart';
import '../../library/widgets/media_thumb.dart';
import '../../library/widgets/song_actions.dart';
import '../data/play_queue.dart';
import '../data/player_rules.dart';
import '../providers/player_controller.dart';
import '../providers/player_data_providers.dart';
import '../widgets/player_sheets.dart';

/// Full player: picture, time bar, controls (with back 10 / forward 30 next to Play), a tool bar (speed, A-B,
/// bookmark, shuffle, repeat), sleep timer, boost, queue.
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final player = ref.read(playerControllerProvider.notifier);
    final item = state.current;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isFavourite = item == null ? false : (ref.watch(isFavouriteProvider(item.uri)).value ?? false);

    if (item == null) {
      // The player was closed (e.g. from the notification) while this screen was open.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return const Scaffold();
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(AppStrings.nowPlaying),
        actions: [
          IconButton(
            tooltip: AppStrings.queue,
            icon: const Icon(Icons.queue_music_rounded),
            onPressed: () => unawaited(showQueueSheet(context)),
          ),
          PopupMenuButton<void>(
            tooltip: AppStrings.moreOptions,
            itemBuilder: (_) => [
              if (item.isVideo)
                PopupMenuItem(
                  onTap: () => unawaited(backToVideo(context, ref)),
                  child: const ListTile(
                    leading: Icon(Icons.ondemand_video_rounded),
                    title: Text(AppStrings.backToVideo),
                  ),
                ),
              PopupMenuItem(
                onTap: () => unawaited(showSleepSheet(context)),
                child: const ListTile(leading: Icon(Icons.bedtime_outlined), title: Text(AppStrings.sleepTimer)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(showSpeedSheet(context)),
                child: const ListTile(leading: Icon(Icons.speed_rounded), title: Text(AppStrings.playbackSpeed)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(jumpToTime(context, ref)),
                child: const ListTile(leading: Icon(Icons.more_time_rounded), title: Text(AppStrings.jumpToTime)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(showBoostSheet(context)),
                child: const ListTile(leading: Icon(Icons.volume_up_outlined), title: Text(AppStrings.boost)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(showBookmarksSheet(context)),
                child: const ListTile(leading: Icon(Icons.bookmarks_outlined), title: Text(AppStrings.bookmarks)),
              ),
              PopupMenuItem(
                onTap: () => tapAbWithMessage(context, ref),
                child: const ListTile(leading: Icon(Icons.repeat_rounded), title: Text(AppStrings.abRepeat)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(saveQueueAsPlaylist(context, ref)),
                child: const ListTile(leading: Icon(Icons.playlist_add_rounded), title: Text(AppStrings.saveQueue)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(showAddToPlaylist(context, [item])),
                child: const ListTile(
                  leading: Icon(Icons.playlist_add_check_rounded),
                  title: Text(AppStrings.addToPlaylist),
                ),
              ),
              PopupMenuItem(
                onTap: () async {
                  final now = await ref
                      .read(appDatabaseProvider)
                      .toggleFavourite(item, listName: AppStrings.favourites);
                  if (context.mounted) {
                    showQuickMessage(
                      context,
                      now ? AppStrings.addedToFavourites : AppStrings.removedFromFavourites,
                      icon: now ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    );
                  }
                },
                child: ListTile(
                  leading: Icon(isFavourite ? Icons.favorite_rounded : Icons.favorite_border_rounded),
                  title: Text(isFavourite ? AppStrings.removeFromFavourites : AppStrings.addToFavourites),
                ),
              ),
              PopupMenuItem(
                onTap: () => unawaited(shareMedia(context, item)),
                child: const ListTile(leading: Icon(Icons.share_rounded), title: Text(AppStrings.share)),
              ),
              PopupMenuItem(
                onTap: () => unawaited(showDetails(context, item, entryFor(ref, item.uri, video: item.isVideo))),
                child: const ListTile(leading: Icon(Icons.info_outline_rounded), title: Text(AppStrings.details)),
              ),
              PopupMenuItem(
                onTap: () {
                  // The A–B repeat range (when set) becomes the first selection.
                  final s = ref.read(playerControllerProvider);
                  final item = s.current;
                  if (item == null) return;
                  final ab = s.ab;
                  openEditor(
                    context,
                    editorRequestFor(
                      item,
                      duration: s.duration,
                      start: ab.isActive ? ab.a : null,
                      end: ab.isActive ? ab.b : null,
                    ),
                  );
                },
                child: const ListTile(leading: Icon(Icons.content_cut_rounded), title: Text(AppStrings.cut)),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            // The picture gives way first, so the controls stay on screen on short phones (about 290 px of
            // controls and text sit under it; about 45 more with "Back to video").
            final byWidth = box.maxWidth - 2 * AppSpacing.xl;
            final byHeight = box.maxHeight - (item.isVideo ? 390 : 345);
            final art = (byWidth < byHeight ? byWidth : byHeight).clamp(96.0, 340.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
              child: Column(
                children: [
                  Center(
                    child: MediaThumb(
                      key: ValueKey(item.uri),
                      uri: item.uri,
                      icon: Icons.music_note_rounded,
                      width: art,
                      height: art,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    item.title,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  if (item.artist != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      item.artist!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  if (item.isVideo) ...[
                    const SizedBox(height: AppSpacing.sm),
                    FilledButton.tonalIcon(
                      onPressed: () => unawaited(backToVideo(context, ref)),
                      icon: const Icon(Icons.ondemand_video_rounded, size: 20),
                      label: const Text(AppStrings.backToVideo),
                      style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  const _TimeBar(),
                  const SizedBox(height: AppSpacing.sm),
                  _MainControls(state: state, player: player),
                  const SizedBox(height: AppSpacing.lg),
                  _ToolBar(state: state, player: player),
                  const SizedBox(height: AppSpacing.sm),
                  _StatusLine(state: state),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Time bar you can drag, with "1:05 / -3:20" under it.
class _TimeBar extends ConsumerStatefulWidget {
  const _TimeBar();

  @override
  ConsumerState<_TimeBar> createState() => _TimeBarState();
}

class _TimeBarState extends ConsumerState<_TimeBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final duration = ref.watch(playerControllerProvider.select((s) => s.duration));
    final position = ref.watch(playerPositionProvider).value ?? Duration.zero;
    final maxMs = duration.inMilliseconds.toDouble();
    final shownMs = (_dragMs ?? position.inMilliseconds.toDouble()).clamp(0.0, maxMs <= 0 ? 0.0 : maxMs);
    final shown = Duration(milliseconds: shownMs.round());
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      children: [
        Slider(
          value: shownMs,
          max: maxMs <= 0 ? 1 : maxMs,
          label: formatDuration(shown),
          onChanged: maxMs <= 0 ? null : (v) => setState(() => _dragMs = v),
          onChangeEnd: maxMs <= 0
              ? null
              : (v) {
                  setState(() => _dragMs = null);
                  unawaited(ref.read(playerControllerProvider.notifier).seek(Duration(milliseconds: v.round())));
                },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDuration(shown), style: style),
              Text(duration > Duration.zero ? '-${formatDuration(duration - shown)}' : '', style: style),
            ],
          ),
        ),
      ],
    );
  }
}

/// previous · back 10 · PLAY · forward 30 · next (phone test round 5: the seek buttons sit next to Play).
class _MainControls extends StatelessWidget {
  const _MainControls({required this.state, required this.player});

  final PlayerState state;
  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    // On very narrow phones (320 wide) the row shrinks a little instead of running off the edge.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.sm,
        children: [
          IconButton(
            tooltip: AppStrings.previous,
            iconSize: 36,
            icon: const Icon(Icons.skip_previous_rounded),
            onPressed: () => unawaited(player.previous()),
          ),
          IconButton(
            tooltip: AppStrings.back10,
            iconSize: 30,
            icon: const Icon(Icons.replay_10_rounded),
            onPressed: () => unawaited(player.rewind()),
          ),
          SizedBox(
            width: 76,
            height: 76,
            child: IconButton.filled(
              tooltip: state.playing ? AppStrings.pause : AppStrings.play,
              iconSize: 42,
              icon: Icon(state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              onPressed: () => unawaited(player.togglePlay()),
            ),
          ),
          IconButton(
            tooltip: AppStrings.forward30,
            iconSize: 30,
            icon: const Icon(Icons.forward_30_rounded),
            onPressed: () => unawaited(player.forward()),
          ),
          IconButton(
            tooltip: AppStrings.next,
            iconSize: 36,
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: () => unawaited(player.next()),
          ),
        ],
      ),
    );
  }
}

/// One rounded bar of equal tools, each an icon with a short word under it: Speed · A-B · Mark · Shuffle · Repeat.
class _ToolBar extends ConsumerWidget {
  const _ToolBar({required this.state, required this.player});

  final PlayerState state;
  final PlayerController player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (repeatIcon, repeatTip, repeatWord) = switch (state.repeat) {
      PlayRepeat.off => (Icons.repeat_rounded, AppStrings.repeatOff, AppStrings.toolRepeat),
      PlayRepeat.all => (Icons.repeat_on_rounded, AppStrings.repeatAll, AppStrings.toolRepeatAll),
      PlayRepeat.one => (Icons.repeat_one_on_rounded, AppStrings.repeatOne, AppStrings.toolRepeatOne),
    };
    final uri = state.current?.uri;
    final marks = uri == null ? const <Bookmark>[] : (ref.watch(bookmarksProvider(uri)).value ?? const []);
    final position = ref.watch(playerPositionProvider).value ?? Duration.zero;
    final marked = bookmarkNearby({for (final b in marks) b.id: b.position}, position) != null;
    final abSet = state.ab.a != null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppSpacing.radius + 4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs, horizontal: AppSpacing.xs),
        child: Row(
          children: [
            _Tool(
              tooltip: AppStrings.speed,
              icon: Icons.speed_rounded,
              word: speedLabel(state.speed),
              active: state.speed != 1.0,
              onTap: () => unawaited(showSpeedSheet(context)),
            ),
            _Tool(
              tooltip: AppStrings.abHint,
              icon: Icons.repeat_rounded,
              word: state.ab.isActive ? 'A-B' : (abSet ? 'A…' : 'A-B'),
              active: abSet,
              onTap: () => tapAbWithMessage(context, ref),
            ),
            _Tool(
              tooltip: marked ? AppStrings.removeBookmark : AppStrings.addBookmark,
              icon: marked ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
              word: AppStrings.toolMark,
              active: marked,
              onTap: () => unawaited(toggleBookmark(context)),
            ),
            _Tool(
              tooltip: state.shuffle ? AppStrings.shuffleOn : AppStrings.shuffleOff,
              icon: state.shuffle ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
              word: AppStrings.toolShuffle,
              active: state.shuffle,
              onTap: () {
                final on = !state.shuffle;
                unawaited(player.toggleShuffle());
                showQuickMessage(
                  context,
                  on ? AppStrings.shuffleOn : AppStrings.shuffleOff,
                  icon: on ? Icons.shuffle_on_rounded : Icons.shuffle_rounded,
                );
              },
            ),
            _Tool(
              tooltip: repeatTip,
              icon: repeatIcon,
              word: repeatWord,
              active: state.repeat != PlayRepeat.off,
              onTap: () {
                final next = PlayRepeat.values[(state.repeat.index + 1) % PlayRepeat.values.length];
                unawaited(player.cycleRepeat());
                final (text, icon) = switch (next) {
                  PlayRepeat.off => (AppStrings.repeatOff, Icons.repeat_rounded),
                  PlayRepeat.all => (AppStrings.repeatAll, Icons.repeat_on_rounded),
                  PlayRepeat.one => (AppStrings.repeatOne, Icons.repeat_one_on_rounded),
                };
                showQuickMessage(context, text, icon: icon);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// A tool of the bar: icon over one short word; orange when it is on.
class _Tool extends StatelessWidget {
  const _Tool({
    required this.tooltip,
    required this.icon,
    required this.word,
    required this.active,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final String word;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = active ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant;
    return Expanded(
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          selected: active,
          label: tooltip,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppSpacing.radius),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 24, color: color),
                    const SizedBox(height: 2),
                    Text(
                      word,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: color,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusLine extends ConsumerWidget {
  const _StatusLine({required this.state});

  final PlayerState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.secondary);
    final lines = <String>[
      if (state.ab.isActive) AppStrings.abLooping(formatDuration(state.ab.a!), formatDuration(state.ab.b!)),
      if (state.ab.a != null && !state.ab.isActive) AppStrings.abSetA,
      if (state.sleep?.endOfItem ?? false) AppStrings.sleepAtEnd,
      if (state.boost != 100) '${AppStrings.boost}: ${AppStrings.boostLabel(state.boost)}',
    ];
    final sleep = state.sleep;
    return Column(
      children: [
        if (sleep != null && !sleep.endOfItem) _SleepCountdown(timer: sleep, style: style),
        for (final line in lines) Text(line, style: style, textAlign: TextAlign.center),
      ],
    );
  }
}

class _SleepCountdown extends StatefulWidget {
  const _SleepCountdown({required this.timer, required this.style});

  final SleepTimer timer;
  final TextStyle? style;

  @override
  State<_SleepCountdown> createState() => _SleepCountdownState();
}

class _SleepCountdownState extends State<_SleepCountdown> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.timer.remaining(DateTime.now()) ?? Duration.zero;
    return Text(AppStrings.sleepLeft(formatDuration(left)), style: widget.style);
  }
}
