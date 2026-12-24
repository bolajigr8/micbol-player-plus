import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/services/routes.dart';
import '../../library/widgets/media_thumb.dart';
import '../providers/player_controller.dart';

/// Small player above the tab dock while something is loaded. Tap → Now playing.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  static const double height = 64;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final item = state.current;
    if (item == null) return const SizedBox.shrink();
    final player = ref.read(playerControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      // TalkBack says "double tap to open Now playing" after the title.
      child: Semantics(
        onTapHint: AppStrings.openNowPlaying,
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => unawaited(context.push(AppRoutes.player)),
            child: SizedBox(
              height: height,
              child: Stack(
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 10),
                      MediaThumb(uri: item.uri, icon: Icons.music_note_rounded, width: 44, height: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            if (item.artist != null)
                              Text(
                                item.artist!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: state.playing ? AppStrings.pause : AppStrings.play,
                        iconSize: 32,
                        icon: Icon(state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                        onPressed: () => unawaited(player.togglePlay()),
                      ),
                      if (state.playing)
                        IconButton(
                          tooltip: AppStrings.next,
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: () => unawaited(player.next()),
                        )
                      else
                        IconButton(
                          tooltip: AppStrings.closePlayer,
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => unawaited(player.close()),
                        ),
                      const SizedBox(width: 4),
                    ],
                  ),
                  const Positioned(left: 0, right: 0, bottom: 0, child: _ProgressLine()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin orange line showing how far the song is.
class _ProgressLine extends ConsumerWidget {
  const _ProgressLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = ref.watch(playerControllerProvider.select((s) => s.duration));
    final position = ref.watch(playerPositionProvider).value ?? Duration.zero;
    final fraction = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    return LinearProgressIndicator(value: fraction, minHeight: 2.5, backgroundColor: Colors.transparent);
  }
}
