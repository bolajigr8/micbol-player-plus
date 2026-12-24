import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_strings.dart';
import '../../../core/database/app_database.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/video_window_channel.dart';
import '../../../core/services/routes.dart';
import '../../../core/services/screen_rotation.dart';
import '../../../utils/formatters.dart';
import '../../../widgets/quick_message.dart';
import '../../../widgets/text_prompt_dialog.dart';
import '../../editor/screens/editor_screen.dart';
import '../../library/widgets/media_actions.dart';
import '../../library/widgets/song_actions.dart';
import '../../player/data/player_rules.dart';
import '../providers/video_session.dart';
import '../providers/video_settings.dart';
import '../widgets/video_gestures.dart';
import '../widgets/video_sheets.dart';

/// The video player (S4): always black, full screen. Layout = approved mock-up (docs/design/mockup/VideoPlayer):
/// top: back · title · subtitles · sound track · small window; middle: previous · −10 · play · +10 · next;
/// bottom: time bar + Lock · Speed · Fit screen · Rotate · Play as audio.
class VideoPlayerScreen extends ConsumerStatefulWidget {
  const VideoPlayerScreen({super.key});

  @override
  ConsumerState<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends ConsumerState<VideoPlayerScreen> {
  static const Duration _hideAfter = Duration(seconds: 4);

  bool _controls = true;
  bool _locked = false;
  bool _showUnlock = false;
  double _zoom = 1;
  bool _landscape = false; // every video opens upright; "Rotate" turns it (phone test round 3)
  bool _pipSupported = false;
  bool _leaving = false;
  Timer? _hideTimer;
  // Taken when the screen opens: `ref` can't be used any more while the screen closes (dispose).
  late final VideoSession _session;
  late final VideoWindowChannel _window;
  late final ScreenRotation _rotation;
  late Size _display;

  @override
  void initState() {
    super.initState();
    _session = ref.read(videoSessionProvider.notifier);
    _window = ref.read(videoWindowProvider);
    _rotation = ref.read(screenRotationProvider)..video(landscape: false);
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
    unawaited(_window.pipSupported().then((v) => mounted ? setState(() => _pipSupported = v) : null));
    _scheduleHide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _display = displaySize(context);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    unawaited(_session.close());
    unawaited(_window.setBrightness(null));
    _rotation.pages(_display); // back to upright
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideAfter, () {
      if (!mounted) return;
      if (ref.read(videoSessionProvider).playing) setState(() => _controls = false);
      setState(() => _showUnlock = false);
    });
  }

  /// Any button press keeps the controls on screen a little longer.
  void _touched() => _scheduleHide();

  void _onTap() {
    if (_locked) {
      setState(() => _showUnlock = !_showUnlock);
    } else {
      setState(() => _controls = !_controls);
    }
    _scheduleHide();
  }

  void _setOrientation(bool landscape) {
    setState(() => _landscape = landscape);
    _rotation.video(landscape: landscape);
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(text)));
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    await Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(videoSessionProvider);
    final scale = ref.watch(videoSettingsProvider.select((s) => s.subtitleScale));

    ref
      ..listen(videoSessionProvider.select((s) => s.errorCount), (before, now) {
        if (now > (before ?? 0)) _say(AppStrings.videoFailed);
      })
      ..listen(videoSessionProvider.select((s) => s.active), (_, active) {
        if (!active) unawaited(_leave()); // e.g. "Play as audio"
      })
      ..listen(videoSessionProvider.select((s) => s.playing), (_, playing) {
        if (playing) _scheduleHide();
      })
      ..listen(videoSettingsProvider, (_, _) => _session.settingsChanged());

    final engine = ref.watch(videoEngineProvider);
    final picture = ClipRect(
      child: Transform.scale(
        scale: _zoom,
        child: engine.view(fit: state.fit, subtitleScale: scale),
      ),
    );

    if (state.inPip) {
      return Scaffold(backgroundColor: Colors.black, body: picture);
    }

    final showControls = _controls && !_locked;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          picture,
          VideoGestureLayer(locked: _locked, zoom: _zoom, onZoom: (z) => setState(() => _zoom = z), onTap: _onTap),
          IgnorePointer(
            ignoring: !showControls,
            child: AnimatedOpacity(
              opacity: showControls ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: _Controls(
                state: state,
                pipSupported: _pipSupported,
                onTouched: _touched,
                onBack: () => unawaited(_leave()),
                onLock: () => setState(() {
                  _locked = true;
                  _showUnlock = true;
                  _scheduleHide();
                }),
                onFit: () {
                  _session.cycleFit();
                  setState(() => _zoom = 1);
                },
                onRotate: () => _setOrientation(!_landscape),
                onPip: () async {
                  final ok = await _session.enterPip();
                  if (!ok && mounted) _say(AppStrings.pipNotAvailable);
                },
                onCutSound: () async {
                  final item = state.current;
                  if (item == null) return;
                  final request = editorRequestFor(item, duration: state.duration);
                  final router = GoRouter.of(context);
                  await _session.pause();
                  await _leave();
                  unawaited(router.push(AppRoutes.editor, extra: request));
                },
                onPlayAsAudio: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await _session.playAsAudio();
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(duration: Duration(seconds: 3), content: Text(AppStrings.playAsAudioDone)),
                    );
                },
              ),
            ),
          ),
          if (_locked && _showUnlock)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: AppStrings.unlock,
                    iconSize: 36,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white24,
                      foregroundColor: Colors.white,
                      fixedSize: const Size(72, 72),
                    ),
                    onPressed: () => setState(() {
                      _locked = false;
                      _showUnlock = false;
                      _controls = true;
                      _scheduleHide();
                    }),
                    icon: const Icon(Icons.lock_open_rounded),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    AppStrings.screenLocked,
                    style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Controls extends ConsumerWidget {
  const _Controls({
    required this.state,
    required this.pipSupported,
    required this.onTouched,
    required this.onBack,
    required this.onLock,
    required this.onFit,
    required this.onRotate,
    required this.onPip,
    required this.onPlayAsAudio,
    required this.onCutSound,
  });

  final VideoSessionState state;
  final bool pipSupported;
  final VoidCallback onTouched;
  final VoidCallback onBack;
  final VoidCallback onLock;
  final VoidCallback onFit;
  final VoidCallback onRotate;
  final VoidCallback onPip;
  final VoidCallback onPlayAsAudio;
  final VoidCallback onCutSound;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.read(videoSessionProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    VoidCallback touch(VoidCallback f) => () {
      onTouched();
      f();
    };
    const white = Colors.white;

    Widget roundButton(IconData icon, String tip, VoidCallback? onPressed) => IconButton(
      tooltip: tip,
      iconSize: 30,
      color: white,
      disabledColor: Colors.white38,
      onPressed: onPressed == null ? null : touch(onPressed),
      icon: Icon(icon),
    );

    // The dark layer lets touches through to the video (tap hides, double-tap skips, swipes work);
    // only the buttons themselves take touches.
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(child: ColoredBox(color: Color(0x73000000))),
        SafeArea(
          child: Stack(
            children: [
              // Top bar
              Positioned(
                left: 4,
                right: 8,
                top: 4,
                child: Row(
                  children: [
                    IconButton(
                      tooltip: AppStrings.back,
                      color: white,
                      onPressed: onBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        state.current?.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: white, fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: AppStrings.subtitles,
                      color: white,
                      onPressed: touch(() => unawaited(showSubtitleSheet(context))),
                      icon: const Icon(Icons.subtitles_outlined),
                    ),
                    IconButton(
                      tooltip: AppStrings.soundTrack,
                      color: white,
                      onPressed: touch(() => unawaited(showSoundTrackSheet(context))),
                      icon: const Icon(Icons.audiotrack_outlined),
                    ),
                    if (pipSupported)
                      IconButton(
                        tooltip: AppStrings.smallWindow,
                        color: white,
                        onPressed: touch(onPip),
                        icon: const Icon(Icons.picture_in_picture_alt_outlined),
                      ),
                    _VideoMenu(
                      state: state,
                      onTouched: onTouched,
                      onPlayAsAudio: onPlayAsAudio,
                      onCutSound: onCutSound,
                    ),
                  ],
                ),
              ),
              // Middle: previous · −10 · play · +10 · next
              Center(
                child: FittedBox(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      roundButton(
                        Icons.skip_previous_rounded,
                        AppStrings.previousVideo,
                        () => unawaited(session.previous()),
                      ),
                      const SizedBox(width: 20),
                      roundButton(
                        Icons.replay_10_rounded,
                        AppStrings.back10,
                        () => unawaited(session.skip(-const Duration(seconds: 10))),
                      ),
                      const SizedBox(width: 20),
                      IconButton.filled(
                        tooltip: state.playing ? AppStrings.pause : AppStrings.play,
                        iconSize: 44,
                        style: IconButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          fixedSize: const Size(76, 76),
                        ),
                        onPressed: touch(() => unawaited(session.togglePlay())),
                        icon: Icon(state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      ),
                      const SizedBox(width: 20),
                      roundButton(
                        Icons.forward_10_rounded,
                        AppStrings.forward10,
                        () => unawaited(session.skip(const Duration(seconds: 10))),
                      ),
                      const SizedBox(width: 20),
                      roundButton(
                        Icons.skip_next_rounded,
                        AppStrings.nextVideo,
                        state.hasNext ? () => unawaited(session.next()) : null,
                      ),
                    ],
                  ),
                ),
              ),
              // Bottom: time bar + chips
              Positioned(
                left: 16,
                right: 16,
                bottom: 8,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _VideoTimeBar(duration: state.duration, onTouched: onTouched),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _Chip(icon: Icons.lock_outline_rounded, label: AppStrings.lock, onTap: onLock),
                          _Chip(
                            label: '${AppStrings.speed} ${speedLabel(state.speed)}',
                            onTap: touch(() => unawaited(showVideoSpeedSheet(context))),
                          ),
                          _Chip(label: state.fit.label, onTap: touch(onFit)),
                          _Chip(icon: Icons.screen_rotation_rounded, label: AppStrings.rotate, onTap: touch(onRotate)),
                          _Chip(icon: Icons.content_cut_rounded, label: AppStrings.cutTheSound, onTap: onCutSound),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// ⋮ on the video: Play as audio, Jump to time, playlists, Favourites, Share, Details, Cut the sound.
class _VideoMenu extends ConsumerWidget {
  const _VideoMenu({
    required this.state,
    required this.onTouched,
    required this.onPlayAsAudio,
    required this.onCutSound,
  });

  final VideoSessionState state;
  final VoidCallback onTouched;
  final VoidCallback onPlayAsAudio;
  final VoidCallback onCutSound;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = state.current;
    if (item == null) return const SizedBox.shrink();
    final isFavourite = ref.watch(isFavouriteProvider(item.uri)).value ?? false;
    PopupMenuItem<void> entry(IconData icon, String text, VoidCallback onTap) => PopupMenuItem(
      onTap: onTap,
      child: ListTile(leading: Icon(icon), title: Text(text)),
    );
    return PopupMenuButton<void>(
      tooltip: AppStrings.moreOptions,
      iconColor: Colors.white,
      onOpened: onTouched,
      itemBuilder: (_) => [
        entry(Icons.headphones_rounded, AppStrings.playAsAudio, onPlayAsAudio),
        entry(Icons.more_time_rounded, AppStrings.jumpToTime, () => unawaited(_jump(context, ref))),
        entry(Icons.speed_rounded, AppStrings.playbackSpeed, () => unawaited(showVideoSpeedSheet(context))),
        entry(
          Icons.playlist_add_rounded,
          AppStrings.addToPlaylist,
          () => unawaited(showAddToPlaylist(context, [item])),
        ),
        entry(
          isFavourite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          isFavourite ? AppStrings.removeFromFavourites : AppStrings.addToFavourites,
          () async {
            final now = await ref.read(appDatabaseProvider).toggleFavourite(item, listName: AppStrings.favourites);
            if (context.mounted) {
              showQuickMessage(context, now ? AppStrings.addedToFavourites : AppStrings.removedFromFavourites);
            }
          },
        ),
        entry(Icons.share_rounded, AppStrings.share, () => unawaited(shareMedia(context, item))),
        entry(
          Icons.info_outline_rounded,
          AppStrings.details,
          () => unawaited(showDetails(context, item, entryFor(ref, item.uri, video: true))),
        ),
        entry(Icons.content_cut_rounded, AppStrings.cutTheSound, onCutSound),
      ],
    );
  }

  Future<void> _jump(BuildContext context, WidgetRef ref) async {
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
    await ref.read(videoSessionProvider.notifier).seek(to);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap, this.icon});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.white.withValues(alpha: 0.16),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 18, color: Colors.white), const SizedBox(width: 6)],
                Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoTimeBar extends ConsumerStatefulWidget {
  const _VideoTimeBar({required this.duration, required this.onTouched});

  final Duration duration;
  final VoidCallback onTouched;

  @override
  ConsumerState<_VideoTimeBar> createState() => _VideoTimeBarState();
}

class _VideoTimeBarState extends ConsumerState<_VideoTimeBar> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final position = ref.watch(videoPositionProvider).value ?? Duration.zero;
    final total = widget.duration.inMilliseconds.toDouble();
    final value = (_drag ?? position.inMilliseconds.toDouble()).clamp(0.0, total > 0 ? total : 1.0);
    const style = TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600);
    return Row(
      children: [
        Text(formatDuration(Duration(milliseconds: value.round())), style: style),
        Expanded(
          child: Slider(
            value: value,
            max: total > 0 ? total : 1.0,
            inactiveColor: Colors.white30,
            onChanged: total > 0
                ? (v) {
                    widget.onTouched();
                    setState(() => _drag = v);
                  }
                : null,
            onChangeEnd: (v) {
              setState(() => _drag = null);
              unawaited(ref.read(videoSessionProvider.notifier).seek(Duration(milliseconds: v.round())));
            },
          ),
        ),
        Text(formatDuration(widget.duration), style: style),
      ],
    );
  }
}
