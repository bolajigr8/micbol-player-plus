import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/app_header.dart';
import '../../../widgets/empty_state.dart';
import '../../library/providers/media_opener.dart';
import '../../library/widgets/library_list.dart';
import '../../library/widgets/media_thumb.dart';
import '../../player/providers/player_data_providers.dart';

/// Home tab: "Continue listening" (long files you stopped in the middle). Recent files come later.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = ref.watch(resumePointsProvider).value ?? const [];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const AppHeader(title: AppStrings.appName),
      body: points.isEmpty
          ? const EmptyState(
              icon: Icons.play_circle_outline_rounded,
              title: AppStrings.homeEmptyTitle,
              message: AppStrings.homeEmptyBody,
            )
          : ListView(
              padding: listPadding(context),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, AppSpacing.xs),
                  child: Text(
                    AppStrings.continueListening,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                for (final point in points)
                  ListTile(
                    leading: MediaThumb(
                      uri: point.item.uri,
                      icon: point.item.isVideo ? Icons.movie_outlined : Icons.headphones_rounded,
                    ),
                    title: Text(point.item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(AppStrings.timeLeft(formatDuration(point.remaining))),
                        const SizedBox(height: AppSpacing.xs),
                        LinearProgressIndicator(value: point.fraction, minHeight: 3),
                      ],
                    ),
                    onTap: () => ref.read(mediaOpenerProvider).resume(context, point.item),
                  ),
              ],
            ),
    );
  }
}
