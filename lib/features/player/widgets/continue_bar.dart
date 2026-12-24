import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../utils/formatters.dart';
import '../../library/providers/media_opener.dart';
import '../../library/widgets/media_thumb.dart';
import '../../video/providers/video_session.dart';
import '../providers/last_session.dart';
import '../providers/player_controller.dart';

/// "Continue where you stopped" above the dock when nothing is open: the last song or video, at its last moment.
/// Tap = go on · × = not now.
class ContinueBar extends ConsumerWidget {
  const ContinueBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = ref.watch(lastSessionProvider);
    if (last == null) return const SizedBox.shrink();
    final busy =
        ref.watch(playerControllerProvider.select((s) => s.queue != null)) ||
        ref.watch(videoSessionProvider.select((s) => s.active));
    if (busy) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    void go() => ref.read(mediaOpenerProvider).continueLast(context, last);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: go,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                child: Row(
                  children: [
                    MediaThumb(
                      uri: last.current.uri,
                      icon: last.video ? Icons.movie_outlined : Icons.music_note_rounded,
                      width: 44,
                      height: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.continueAt(formatDuration(last.position)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          Text(
                            last.current.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: AppStrings.continuePlaying,
                      iconSize: 32,
                      icon: const Icon(Icons.play_arrow_rounded),
                      onPressed: go,
                    ),
                    IconButton(
                      tooltip: AppStrings.notNow,
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => ref.read(lastSessionProvider.notifier).clear(),
                    ),
                  ],
                ),
              ),
              if (last.fraction != null) LinearProgressIndicator(value: last.fraction, minHeight: 2.5),
            ],
          ),
        ),
      ),
    );
  }
}
