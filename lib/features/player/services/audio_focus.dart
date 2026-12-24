import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/services/storage_service.dart';

/// What other sound on the phone asks of the player.
enum FocusEvent {
  /// A call or another app playing: pause.
  pause,

  /// The call ended: carry on if we paused for it.
  resume,

  /// A short sound (navigation, notification): play quieter.
  duck,
  unduck,

  /// Headphones unplugged / Bluetooth disconnected: pause right away.
  noisy,
}

/// Android audio focus, calls, headphones (audio_session). Behind an interface for tests.
abstract interface class AudioFocus {
  /// Asks Android for the sound. False when not allowed now (e.g. during a call).
  Future<bool> activate();
  Future<void> deactivate();
  Stream<FocusEvent> get events;
}

class PhoneAudioFocus implements AudioFocus {
  PhoneAudioFocus() {
    _session = AudioSession.instance.then((session) async {
      await session.configure(const AudioSessionConfiguration.music());
      _subs
        ..add(
          session.interruptionEventStream.listen((event) {
            final focus = switch ((event.begin, event.type)) {
              (true, AudioInterruptionType.duck) => FocusEvent.duck,
              (true, _) => FocusEvent.pause,
              (false, AudioInterruptionType.duck) => FocusEvent.unduck,
              (false, AudioInterruptionType.pause) => FocusEvent.resume,
              // "unknown" end: Android took the sound for a long time; don't restart by surprise.
              (false, AudioInterruptionType.unknown) => null,
            };
            if (focus != null) _events.add(focus);
          }),
        )
        ..add(session.becomingNoisyEventStream.listen((_) => _events.add(FocusEvent.noisy)));
      return session;
    });
  }

  late final Future<AudioSession> _session;
  final List<StreamSubscription<Object?>> _subs = [];
  final StreamController<FocusEvent> _events = StreamController<FocusEvent>.broadcast();

  @override
  Stream<FocusEvent> get events => _events.stream;

  @override
  Future<bool> activate() async => (await _session).setActive(true);

  @override
  Future<void> deactivate() async {
    await (await _session).setActive(false);
  }
}

/// Asks for "Show notifications" (Android 13+) once, the first time something plays. Playing works either way.
abstract interface class NotificationAsker {
  Future<void> askOnce();
}

class PhoneNotificationAsker implements NotificationAsker {
  PhoneNotificationAsker(this._storage);

  final StorageService _storage;

  @override
  Future<void> askOnce() async {
    if (_storage.getBool(StorageKey.notificationAsked) ?? false) return;
    await _storage.setBool(StorageKey.notificationAsked, true);
    try {
      await Permission.notification.request();
    } on Exception {
      // The question could not be shown; music still plays.
    }
  }
}
