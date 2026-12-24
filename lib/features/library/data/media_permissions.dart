import 'package:permission_handler/permission_handler.dart';

import '../../../core/media/media_entry.dart';
import '../../../core/platform/media_library_channel.dart';

/// Where the person stands with letting the app read their music / videos.
enum LibraryAccess {
  /// Not allowed yet (never asked, or said "Don't allow" once) → explain, then ask.
  needsAsk,

  /// "Don't allow" twice, or switched off in phone settings → only the phone settings can change it.
  blocked,

  /// Android 14+: only some videos were chosen → show them, offer "Choose more".
  limited,

  granted,
}

/// Asks Android for read access to audio or video. Behind an interface so tests use a fake.
abstract interface class MediaPermissions {
  Future<LibraryAccess> status(MediaKind kind);
  Future<LibraryAccess> request(MediaKind kind);
  Future<bool> openPhoneSettings();
}

/// The real one. Android 13+ has separate audio/video permissions; Android 7–12 has one read-only "storage".
class PhoneMediaPermissions implements MediaPermissions {
  PhoneMediaPermissions(this._channel);

  final MediaLibraryChannel _channel;
  int? _sdk;

  Future<Permission> _permissionFor(MediaKind kind) async {
    final sdk = _sdk ??= await _channel.sdkInt();
    if (sdk < 33) return Permission.storage;
    return kind == MediaKind.audio ? Permission.audio : Permission.videos;
  }

  @override
  Future<LibraryAccess> status(MediaKind kind) async => _map(await (await _permissionFor(kind)).status);

  @override
  Future<LibraryAccess> request(MediaKind kind) async => _map(await (await _permissionFor(kind)).request());

  @override
  Future<bool> openPhoneSettings() => openAppSettings();

  static LibraryAccess _map(PermissionStatus status) => switch (status) {
    PermissionStatus.granted => LibraryAccess.granted,
    PermissionStatus.limited => LibraryAccess.limited,
    PermissionStatus.permanentlyDenied || PermissionStatus.restricted => LibraryAccess.blocked,
    PermissionStatus.denied || PermissionStatus.provisional => LibraryAccess.needsAsk,
  };
}
