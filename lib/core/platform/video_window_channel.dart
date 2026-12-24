import 'package:flutter/services.dart';

import 'media_job.dart';

/// Media volume: [current] of [max] steps (like the volume keys).
class VolumeLevel {
  const VolumeLevel(this.current, this.max);

  final int current;
  final int max;

  double get fraction => max <= 0 ? 0 : current / max;
}

/// Dart side of VideoWindow.kt: this window's brightness, media volume, picture-in-picture.
/// Every call is safe: a phone that refuses just leaves things as they were.
class VideoWindowChannel {
  const VideoWindowChannel([
    this._channel = NativeChannels.videoWindow,
    this._events = NativeChannels.videoWindowEvents,
  ]);

  final MethodChannel _channel;
  final EventChannel _events;

  Future<double> brightness() async => await _safe(() => _channel.invokeMethod<double>('getBrightness')) ?? 0.5;

  /// null = follow the phone's own brightness again.
  Future<void> setBrightness(double? value) =>
      _safe(() => _channel.invokeMethod<void>('setBrightness', {'value': value}));

  Future<VolumeLevel> volume() async {
    final map = await _safe(() => _channel.invokeMapMethod<String, Object?>('getVolume'));
    return VolumeLevel((map?['current'] as num?)?.toInt() ?? 0, (map?['max'] as num?)?.toInt() ?? 15);
  }

  Future<void> setVolume(int index) => _safe(() => _channel.invokeMethod<void>('setVolume', {'index': index}));

  /// The screen stays on (while a file is saved).
  Future<void> setKeepScreenOn({required bool on}) =>
      _safe(() => _channel.invokeMethod<void>('setKeepScreenOn', {'on': on}));

  /// Both sides of a direction work, also when the phone's auto-rotate is off.
  Future<void> setRotation(RotationMode mode) =>
      _safe(() => _channel.invokeMethod<void>('setRotation', {'mode': mode.name}));

  Future<bool> pipSupported() async => await _safe(() => _channel.invokeMethod<bool>('pipSupported')) ?? false;

  /// Opens the small floating window. False if the phone can't or won't.
  Future<bool> enterPip(int width, int height) async =>
      await _safe(() => _channel.invokeMethod<bool>('enterPip', {'width': width, 'height': height})) ?? false;

  /// While a video plays: leaving the app with Home opens the small window by itself.
  Future<void> setAutoPip({required bool enabled, int width = 16, int height = 9}) =>
      _safe(() => _channel.invokeMethod<void>('setAutoPip', {'enabled': enabled, 'width': width, 'height': height}));

  /// true = the small window opened, false = back to full screen (or closed).
  Stream<bool> get pipChanges => _events.receiveBroadcastStream().map((e) => e == true);

  static Future<T?> _safe<T>(Future<T?> Function() call) async {
    try {
      return await call();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// How the screen may turn. landscape / portrait: both sides of it · upright: the normal pages on a phone ·
/// any: as the phone is set (tablets).
enum RotationMode { landscape, portrait, upright, any }
