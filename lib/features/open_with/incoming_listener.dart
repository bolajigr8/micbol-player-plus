import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_spacing.dart';
import '../../constants/app_strings.dart';
import '../../core/media/queue_item.dart';
import '../../core/platform/file_picker_channel.dart';
import '../../core/platform/incoming_channel.dart';
import '../../core/services/routes.dart';
import '../editor/providers/editor_controller.dart';
import '../editor/screens/editor_screen.dart';
import '../library/providers/media_opener.dart';
import '../player/providers/player_controller.dart';

/// Files handed over by other apps (S6). Tests replace the stream.
final incomingBatchesProvider = Provider<Stream<IncomingBatch>>((_) => const IncomingChannel().batches);

/// Listens for "Open with" / "Share to" while the app runs (and gets the one that started it).
/// Open with → plays at once (music player or video screen). Share to → asks: Play or Cut.
class IncomingListener extends ConsumerStatefulWidget {
  const IncomingListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<IncomingListener> createState() => _IncomingListenerState();
}

class _IncomingListenerState extends ConsumerState<IncomingListener> {
  StreamSubscription<IncomingBatch>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(incomingBatchesProvider).listen((batch) => unawaited(_handle(batch)), onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _handle(IncomingBatch batch) async {
    if (!mounted) return;
    final files = batch.files;
    if (files.isEmpty) {
      _say(AppStrings.incomingFailed);
      return;
    }
    if (batch.shared && files.length == 1) {
      final choice = await _ask(files.single);
      if (choice == null || !mounted) return;
      if (choice == _Choice.cut) {
        openEditor(context, requestFor(files.single));
        return;
      }
    }
    _play(files);
  }

  /// Plays the files: videos on the video screen, sounds in the music player (Now playing opens).
  void _play(List<PickedMedia> files) {
    final videos = [
      for (final f in files)
        if (f.hasVideo) itemFor(f),
    ];
    final sounds = [
      for (final f in files)
        if (!f.hasVideo) itemFor(f),
    ];
    // The first file decides (a batch of mixed files is rare).
    if (files.first.hasVideo) {
      ref.read(mediaOpenerProvider).playVideos(context, videos, 0);
      return;
    }
    unawaited(ref.read(playerControllerProvider.notifier).playItems(sounds, 0));
    unawaited(GoRouter.of(context).push(AppRoutes.player));
  }

  Future<_Choice?> _ask(PickedMedia file) => showModalBottomSheet<_Choice>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
            child: Text(
              titleOf(file.name),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded),
            title: Text(file.hasVideo ? AppStrings.playVideo : AppStrings.play),
            onTap: () => Navigator.pop(context, _Choice.play),
          ),
          ListTile(
            leading: const Icon(Icons.content_cut_rounded),
            title: Text(file.hasVideo ? AppStrings.cutTheSound : AppStrings.cut),
            onTap: () => Navigator.pop(context, _Choice.cut),
          ),
        ],
      ),
    ),
  );

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(text)));

  @override
  Widget build(BuildContext context) => widget.child;
}

enum _Choice { play, cut }

/// "Sermon 12.mp3" → "Sermon 12".
String titleOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

QueueItem itemFor(PickedMedia f) =>
    QueueItem(uri: f.uri, title: titleOf(f.name), durationMs: f.durationMs, isVideo: f.hasVideo);

EditorRequest requestFor(PickedMedia f) =>
    EditorRequest(uri: f.uri, title: titleOf(f.name), duration: f.duration, isVideo: f.hasVideo);
