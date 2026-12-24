import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/platform_providers.dart';
import '../platform/video_window_channel.dart';

/// Phones show the normal pages upright; tablets and opened foldables (600 dp and wider) may turn freely.
RotationMode pageRotation(Size screen) => screen.shortestSide < 600 ? RotationMode.upright : RotationMode.any;

/// The whole display in dp (not the app's window: that is tiny while a video is in the small window).
Size displaySize(BuildContext context) {
  final display = View.of(context).display;
  return display.size / display.devicePixelRatio;
}

/// The one place that decides how the screen may turn. It remembers the last wish, because Android can drop a
/// request made while the app is minimised or in the small window: [apply] sends it again when the app comes back.
class ScreenRotation {
  ScreenRotation(this._window);

  final VideoWindowChannel _window;
  RotationMode _wanted = RotationMode.any;

  /// Home, Music, Videos, the editor … everything except the video screen. [screen] = the display in dp.
  void pages(Size screen) => _want(pageRotation(screen));

  /// The video screen: sideways or upright, as the video (or the Rotate button) asks; turning the phone around
  /// shows the other side.
  void video({required bool landscape}) => _want(landscape ? RotationMode.landscape : RotationMode.portrait);

  /// The cut editor (phone test round 4): turns as the phone is turned, if its auto-rotate is on.
  void free() => _want(RotationMode.any);

  void apply() => unawaited(_window.setRotation(_wanted));

  void _want(RotationMode wanted) {
    _wanted = wanted;
    apply();
  }
}

final screenRotationProvider = Provider<ScreenRotation>((ref) => ScreenRotation(ref.watch(videoWindowProvider)));
