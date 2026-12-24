import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/storage_service.dart';

/// Settings → Video: each gesture can be switched off; small window when leaving; subtitle size.
class VideoSettings {
  const VideoSettings({
    this.swipeLevels = true,
    this.swipeSeek = true,
    this.doubleTap = true,
    this.pinchZoom = true,
    this.autoPip = true,
    this.subtitleScale = 1.0,
  });

  /// Swipe up/down: left side = brightness, right side = volume.
  final bool swipeLevels;

  /// Swipe sideways = move in the video.
  final bool swipeSeek;

  /// Double-tap left / right = −10 / +10 s.
  final bool doubleTap;

  /// Pinch = zoom.
  final bool pinchZoom;

  /// Leaving the app while a video plays opens the small floating window.
  final bool autoPip;

  final double subtitleScale;

  VideoSettings copyWith({
    bool? swipeLevels,
    bool? swipeSeek,
    bool? doubleTap,
    bool? pinchZoom,
    bool? autoPip,
    double? subtitleScale,
  }) => VideoSettings(
    swipeLevels: swipeLevels ?? this.swipeLevels,
    swipeSeek: swipeSeek ?? this.swipeSeek,
    doubleTap: doubleTap ?? this.doubleTap,
    pinchZoom: pinchZoom ?? this.pinchZoom,
    autoPip: autoPip ?? this.autoPip,
    subtitleScale: subtitleScale ?? this.subtitleScale,
  );
}

class VideoSettingsNotifier extends Notifier<VideoSettings> {
  StorageService get _storage => ref.read(storageServiceProvider);

  @override
  VideoSettings build() {
    final s = ref.watch(storageServiceProvider);
    return VideoSettings(
      swipeLevels: s.getBool(StorageKey.videoSwipeLevels) ?? true,
      swipeSeek: s.getBool(StorageKey.videoSwipeSeek) ?? true,
      doubleTap: s.getBool(StorageKey.videoDoubleTap) ?? true,
      pinchZoom: s.getBool(StorageKey.videoPinchZoom) ?? true,
      autoPip: s.getBool(StorageKey.videoAutoPip) ?? true,
      subtitleScale: s.getDouble(StorageKey.videoSubtitleScale) ?? 1.0,
    );
  }

  Future<void> setSwipeLevels(bool on) async {
    state = state.copyWith(swipeLevels: on);
    await _storage.setBool(StorageKey.videoSwipeLevels, on);
  }

  Future<void> setSwipeSeek(bool on) async {
    state = state.copyWith(swipeSeek: on);
    await _storage.setBool(StorageKey.videoSwipeSeek, on);
  }

  Future<void> setDoubleTap(bool on) async {
    state = state.copyWith(doubleTap: on);
    await _storage.setBool(StorageKey.videoDoubleTap, on);
  }

  Future<void> setPinchZoom(bool on) async {
    state = state.copyWith(pinchZoom: on);
    await _storage.setBool(StorageKey.videoPinchZoom, on);
  }

  Future<void> setAutoPip(bool on) async {
    state = state.copyWith(autoPip: on);
    await _storage.setBool(StorageKey.videoAutoPip, on);
  }

  Future<void> setSubtitleScale(double scale) async {
    state = state.copyWith(subtitleScale: scale);
    await _storage.setDouble(StorageKey.videoSubtitleScale, scale);
  }
}

final videoSettingsProvider = NotifierProvider<VideoSettingsNotifier, VideoSettings>(VideoSettingsNotifier.new);
