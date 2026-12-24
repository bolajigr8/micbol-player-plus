import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../player/data/player_rules.dart';
import '../../player/widgets/player_sheets.dart';
import '../data/video_rules.dart';
import '../providers/video_session.dart';
import '../providers/video_settings.dart';

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(text)));

Future<void> showVideoSpeedSheet(BuildContext context) => showPlayerSheet(context, AppStrings.speed, (context, ref) {
  final speed = ref.watch(videoSessionProvider.select((s) => s.speed));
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
              onSelected: (_) => unawaited(ref.read(videoSessionProvider.notifier).setSpeed(s)),
            ),
        ],
      ),
    ],
  );
});

/// Subtitles: the video's own tracks, a chosen file, timing (earlier / later) and size.
Future<void> showSubtitleSheet(BuildContext context) {
  final messenger = ScaffoldMessenger.of(context);
  return showPlayerSheet(context, AppStrings.subtitles, (context, ref) {
    final tracks = ref.watch(videoSessionProvider.select((s) => s.tracks));
    final delay = ref.watch(videoSessionProvider.select((s) => s.subtitleDelay));
    final scale = ref.watch(videoSettingsProvider.select((s) => s.subtitleScale));
    final session = ref.read(videoSessionProvider.notifier);
    final theme = Theme.of(context);

    Widget choice(String id, String label) => RadioListTile<String>(value: id, title: Text(label), dense: true);

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      children: [
        RadioGroup<String>(
          groupValue: tracks.subtitleId,
          onChanged: (id) {
            if (id != null) unawaited(session.setSubtitle(id));
          },
          child: Column(
            children: [choice('no', AppStrings.subtitlesOff), for (final t in tracks.subtitles) choice(t.id, t.label)],
          ),
        ),
        if (tracks.subtitles.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
            child: Text(AppStrings.noSubtitlesInVideo, style: theme.textTheme.bodySmall),
          ),
        ListTile(
          leading: const Icon(Icons.note_add_outlined),
          title: const Text(AppStrings.chooseSubtitleFile),
          onTap: () async {
            final result = await session.chooseSubtitleFile();
            switch (result) {
              case SubtitleFileResult.added:
                _say(messenger, AppStrings.subtitleAdded);
              case SubtitleFileResult.notSubtitle:
                _say(messenger, AppStrings.notSubtitleFile);
              case SubtitleFileResult.unreadable:
                _say(messenger, AppStrings.subtitleUnreadable);
              case SubtitleFileResult.cancelled:
                break;
            }
          },
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Row(
            children: [
              Expanded(child: Text(AppStrings.subtitleTiming, style: theme.textTheme.titleSmall)),
              TextButton(
                onPressed: () => unawaited(session.shiftSubtitles(-1)),
                child: const Text(AppStrings.subtitleEarlier),
              ),
              GestureDetector(
                onLongPress: () => unawaited(session.shiftSubtitles(0)),
                child: SizedBox(
                  width: 72,
                  child: Text(delayLabel(delay), textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
                ),
              ),
              TextButton(
                onPressed: () => unawaited(session.shiftSubtitles(1)),
                child: const Text(AppStrings.subtitleLater),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
          child: Text(AppStrings.subtitleSize, style: theme.textTheme.titleSmall),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (var i = 0; i < subtitleScales.length; i++)
                ChoiceChip(
                  label: Text(AppStrings.subtitleSizeNames[i]),
                  selected: scale == subtitleScales[i],
                  onSelected: (_) =>
                      unawaited(ref.read(videoSettingsProvider.notifier).setSubtitleScale(subtitleScales[i])),
                ),
            ],
          ),
        ),
      ],
    );
  });
}

/// Sound track (e.g. language) of the video.
Future<void> showSoundTrackSheet(BuildContext context) =>
    showPlayerSheet(context, AppStrings.soundTrack, (context, ref) {
      final tracks = ref.watch(videoSessionProvider.select((s) => s.tracks));
      final session = ref.read(videoSessionProvider.notifier);
      if (tracks.audio.length <= 1) {
        return const Padding(
          padding: EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
          child: Text(AppStrings.oneSoundTrack),
        );
      }
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        children: [
          RadioGroup<String>(
            groupValue: tracks.audioId,
            onChanged: (id) {
              if (id != null) unawaited(session.setAudioTrack(id));
            },
            child: Column(
              children: [
                for (final t in tracks.audio) RadioListTile<String>(value: t.id, title: Text(t.label), dense: true),
              ],
            ),
          ),
        ],
      );
    });
