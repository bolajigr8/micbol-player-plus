import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../core/platform/file_picker_channel.dart';
import '../../../core/services/routes.dart';
import '../../player/providers/last_session.dart';
import '../../player/providers/player_controller.dart';
import '../../video/providers/video_session.dart';

/// The one place that decides what happens when a song or video is tapped.
/// Audio → the music player (S3), video → the video screen (S4); the list it was tapped in becomes the queue
/// (only the same kind: songs play on through songs, videos through the videos of that list).
class MediaOpener {
  const MediaOpener(this._ref);

  final Ref _ref;

  /// [queue] is the list the file was tapped in.
  void open(BuildContext context, MediaEntry entry, {List<MediaEntry> queue = const []}) {
    final list = [
      for (final e in queue.isEmpty ? [entry] : queue)
        if (e.kind == entry.kind) e,
    ];
    final found = list.indexWhere((e) => e.id == entry.id);
    final items = [for (final e in list) QueueItem.fromEntry(e)];
    final index = found < 0 ? 0 : found;
    if (entry.kind == MediaKind.video) return playVideos(context, items, index);
    unawaited(_ref.read(playerControllerProvider.notifier).playItems(items, index));
  }

  /// A file chosen with "Open one file".
  void openPicked(BuildContext context, PickedMedia media) {
    final item = QueueItem(
      uri: media.uri,
      title: _withoutExtension(media.name),
      durationMs: media.durationMs,
      isVideo: media.hasVideo,
    );
    if (media.hasVideo) return playVideos(context, [item], 0);
    unawaited(_ref.read(playerControllerProvider.notifier).playItems([item], 0));
  }

  /// Home → "Continue where you stopped".
  void resume(BuildContext context, QueueItem item) {
    if (item.isVideo) return playVideos(context, [item], 0);
    unawaited(_ref.read(playerControllerProvider.notifier).resumeItem(item));
  }

  /// "Continue where you stopped" above the dock.
  void continueLast(BuildContext context, LastSession last) {
    if (last.video) return playVideos(context, last.items, last.index, startAt: last.startAt);
    unawaited(_ref.read(playerControllerProvider.notifier).playItems(last.items, last.index, startAt: last.startAt));
  }

  /// Opens the video screen and starts [items] at [index].
  void playVideos(BuildContext context, List<QueueItem> items, int index, {Duration? startAt}) {
    if (items.isEmpty) return;
    unawaited(_ref.read(videoSessionProvider.notifier).start(items, index, startAt: startAt));
    unawaited(GoRouter.of(context).push(AppRoutes.video));
  }

  static String _withoutExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}

final mediaOpenerProvider = Provider<MediaOpener>(MediaOpener.new);
