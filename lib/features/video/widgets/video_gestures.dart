import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/video_window_channel.dart';
import '../../../utils/formatters.dart';
import '../data/video_rules.dart';
import '../providers/video_session.dart';
import '../providers/video_settings.dart';

enum _Mode { none, pending, seek, brightness, volume, zoom }

/// Touch on the video: tap = show/hide controls; double-tap left/right = −10/+10 s, every further tap 10 s more
/// (middle = play/pause); hold = double speed until the finger is lifted;
/// swipe up/down left = brightness, right = volume; swipe sideways = move; pinch = zoom.
/// Each can be switched off in Settings → Video. Touches that start at the screen edges are left to Android
/// (its Back gesture). While [locked], only the tap works.
class VideoGestureLayer extends ConsumerStatefulWidget {
  const VideoGestureLayer({
    super.key,
    required this.locked,
    required this.zoom,
    required this.onZoom,
    required this.onTap,
  });

  final bool locked;
  final double zoom;
  final ValueChanged<double> onZoom;
  final VoidCallback onTap;

  @override
  ConsumerState<VideoGestureLayer> createState() => _VideoGestureLayerState();
}

class _VideoGestureLayerState extends ConsumerState<VideoGestureLayer> {
  static const double _edge = 24;
  static const double _slop = 12;

  _Mode _mode = _Mode.none;
  Offset _start = Offset.zero;
  double _startLevel = 0;
  double _startZoom = 1;
  Duration _seekFrom = Duration.zero;
  Duration? _seekTo;
  Offset? _tapAt;

  // Tap, tap, tap … on one side adds up: 10, 20, 30 s.
  static const Duration _skipGoesOn = Duration(milliseconds: 900);
  Duration _skipFrom = Duration.zero;
  int _skipSteps = 0;
  DateTime _skippedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Set while the finger is held (2×): needed when the screen closes meanwhile.
  VideoSession? _fast;

  double _brightness = 0.5;
  VolumeLevel _volume = const VolumeLevel(0, 15);

  /// What the middle of the screen shows during a gesture.
  IconData? _icon;
  String? _text;
  double? _bar;
  Timer? _hideFeedback;

  VideoWindowChannel get _window => ref.read(videoWindowProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_readLevels());
  }

  @override
  void dispose() {
    _hideFeedback?.cancel();
    unawaited(_fast?.holdFast(on: false));
    super.dispose();
  }

  Future<void> _readLevels() async {
    final b = await _window.brightness();
    final v = await _window.volume();
    if (!mounted) return;
    _brightness = b;
    _volume = v;
  }

  void _show(IconData icon, String text, {double? bar, bool briefly = false}) {
    _hideFeedback?.cancel();
    setState(() {
      _icon = icon;
      _text = text;
      _bar = bar;
    });
    if (briefly) _hideFeedback = Timer(const Duration(milliseconds: 700), _clear);
  }

  void _clear() {
    if (!mounted) return;
    setState(() {
      _icon = null;
      _text = null;
      _bar = null;
    });
  }

  bool _inEdge(Offset p, Size size) {
    final insets = MediaQuery.systemGestureInsetsOf(context);
    return p.dx < math.max(insets.left, _edge) ||
        p.dx > size.width - math.max(insets.right, _edge) ||
        p.dy < math.max(insets.top, _edge) ||
        p.dy > size.height - math.max(insets.bottom, _edge);
  }

  void _onDoubleTap(Size size) {
    final side = _sideOf(size);
    if (side != 0 && ref.read(videoSettingsProvider).doubleTap) return _skip(side);
    unawaited(ref.read(videoSessionProvider.notifier).togglePlay());
  }

  /// −1 = left third, 1 = right third, 0 = middle.
  int _sideOf(Size size) {
    final at = _tapAt;
    if (at == null) return 0;
    return at.dx < size.width / 3 ? -1 : (at.dx > size.width * 2 / 3 ? 1 : 0);
  }

  bool get _skipping => DateTime.now().difference(_skippedAt) < _skipGoesOn;

  void _skip(int side) {
    if (!_skipping || _skipSteps.sign != side) {
      _skipFrom = ref.read(videoEngineProvider).position;
      _skipSteps = 0;
    }
    _skipSteps += side;
    _skippedAt = DateTime.now();
    unawaited(ref.read(videoSessionProvider.notifier).seek(_skipFrom + videoSkipStep * _skipSteps));
    final seconds = (videoSkipStep * _skipSteps.abs()).inSeconds;
    _show(
      side < 0 ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded,
      side < 0 ? '−$seconds s' : '+$seconds s',
      briefly: true,
    );
  }

  void _onTap(Size size) {
    final side = _sideOf(size);
    if (!widget.locked && _skipping && side != 0 && side == _skipSteps.sign) return _skip(side);
    widget.onTap();
  }

  void _holdStart() {
    final state = ref.read(videoSessionProvider);
    if (!state.playing) return;
    final session = ref.read(videoSessionProvider.notifier);
    _fast = session;
    unawaited(session.holdFast(on: true));
    unawaited(HapticFeedback.selectionClick());
    _show(Icons.fast_forward_rounded, AppStrings.heldSpeed(heldSpeed(state.speed).round()));
  }

  void _holdEnd() {
    final session = _fast;
    if (session == null) return;
    _fast = null;
    unawaited(session.holdFast(on: false));
    _clear();
  }

  void _onStart(ScaleStartDetails d, Size size) {
    _start = d.localFocalPoint;
    _mode = _inEdge(d.localFocalPoint, size) ? _Mode.none : _Mode.pending;
    _startZoom = widget.zoom;
    if (_mode == _Mode.pending) unawaited(_readLevels()); // the volume keys may have changed it
  }

  void _onUpdate(ScaleUpdateDetails d, Size size) {
    if (_mode == _Mode.none) return;
    final settings = ref.read(videoSettingsProvider);
    if (d.pointerCount >= 2) {
      if (!settings.pinchZoom || (_mode != _Mode.pending && _mode != _Mode.zoom)) return;
      _mode = _Mode.zoom;
      final z = (_startZoom * d.scale).clamp(minZoom, maxZoom);
      widget.onZoom(z);
      _show(Icons.zoom_in_rounded, '${(z * 100).round()}%');
      return;
    }
    final delta = d.localFocalPoint - _start;
    if (_mode == _Mode.pending) {
      if (delta.distance < _slop) return;
      if (delta.dx.abs() > delta.dy.abs()) {
        if (!settings.swipeSeek) return _stop();
        _mode = _Mode.seek;
        _seekFrom = ref.read(videoEngineProvider).position;
      } else {
        if (!settings.swipeLevels) return _stop();
        final left = _start.dx < size.width / 2;
        _mode = left ? _Mode.brightness : _Mode.volume;
        _startLevel = left ? _brightness : _volume.fraction;
      }
    }
    switch (_mode) {
      case _Mode.seek:
        final length = ref.read(videoSessionProvider).duration;
        final to = seekTarget(from: _seekFrom, dx: delta.dx, width: size.width, length: length);
        _seekTo = to;
        final diff = to - _seekFrom;
        final sign = diff.isNegative ? '−' : '+';
        _show(Icons.swap_horiz_rounded, '${formatDuration(to)}  ($sign${formatDuration(diff.abs())})');
      case _Mode.brightness:
        _brightness = levelAfterSwipe(from: _startLevel, dy: delta.dy, height: size.height);
        unawaited(_window.setBrightness(_brightness));
        _show(Icons.brightness_6_rounded, AppStrings.percent(_brightness), bar: _brightness);
      case _Mode.volume:
        final level = levelAfterSwipe(from: _startLevel, dy: delta.dy, height: size.height);
        final index = (level * _volume.max).round();
        if (index != _volume.current) {
          _volume = VolumeLevel(index, _volume.max);
          unawaited(_window.setVolume(index));
        }
        _show(
          index == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          AppStrings.percent(_volume.fraction),
          bar: _volume.fraction,
        );
      case _Mode.none:
      case _Mode.pending:
      case _Mode.zoom:
        break;
    }
  }

  void _onEnd() {
    final to = _seekTo;
    if (_mode == _Mode.seek && to != null) unawaited(ref.read(videoSessionProvider.notifier).seek(to));
    _stop();
  }

  void _stop() {
    _mode = _Mode.none;
    _seekTo = null;
    if (_icon != null) {
      _hideFeedback?.cancel();
      _hideFeedback = Timer(const Duration(milliseconds: 400), _clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = widget.locked;
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _tapAt = d.localPosition,
          onTap: () => _onTap(size),
          onDoubleTapDown: locked ? null : (d) => _tapAt = d.localPosition,
          onLongPressStart: locked ? null : (_) => _holdStart(),
          onLongPressEnd: locked ? null : (_) => _holdEnd(),
          onLongPressCancel: locked ? null : _holdEnd,
          onDoubleTap: locked ? null : () => _onDoubleTap(size),
          onScaleStart: locked ? null : (d) => _onStart(d, size),
          onScaleUpdate: locked ? null : (d) => _onUpdate(d, size),
          onScaleEnd: locked ? null : (_) => _onEnd(),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_icon != null)
                Center(
                  child: _Feedback(icon: _icon!, text: _text ?? '', bar: _bar),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.icon, required this.text, this.bar});

  final IconData icon;
  final String text;
  final double? bar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(16)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 32),
          const SizedBox(height: 6),
          Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
          ),
          if (bar != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: 120,
              child: LinearProgressIndicator(
                value: bar,
                minHeight: 4,
                color: Colors.white,
                backgroundColor: Colors.white24,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
