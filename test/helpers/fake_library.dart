import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/media/media_entry.dart';
import 'package:micbol_player/core/platform/media_library_channel.dart';
import 'package:micbol_player/core/platform/platform_providers.dart';
import 'package:micbol_player/features/library/data/media_permissions.dart';
import 'package:micbol_player/features/library/providers/library_providers.dart';
import 'package:micbol_player/features/welcome/welcome_screen.dart';

/// Pretend permissions: start state per kind, what "Allow" gives, and a log of calls.
class FakeMediaPermissions implements MediaPermissions {
  FakeMediaPermissions({
    this.audio = LibraryAccess.needsAsk,
    this.video = LibraryAccess.needsAsk,
    this.onRequest = LibraryAccess.granted,
  });

  LibraryAccess audio;
  LibraryAccess video;
  LibraryAccess onRequest;
  final List<String> calls = [];

  @override
  Future<LibraryAccess> status(MediaKind kind) async => kind == MediaKind.audio ? audio : video;

  @override
  Future<LibraryAccess> request(MediaKind kind) async {
    calls.add('request:${kind.name}');
    if (kind == MediaKind.audio) {
      audio = onRequest;
    } else {
      video = onRequest;
    }
    return onRequest;
  }

  @override
  Future<bool> openPhoneSettings() async {
    calls.add('settings');
    return true;
  }
}

/// Pretend phone media list.
class FakeMediaLibraryChannel extends MediaLibraryChannel {
  FakeMediaLibraryChannel({List<Map<String, Object?>>? audio, List<Map<String, Object?>>? video})
    : audio = audio ?? [],
      video = video ?? [];

  List<Map<String, Object?>> audio;
  List<Map<String, Object?>> video;

  /// When set, the next scans fail with this code.
  String? failWith;
  int scans = 0;
  // ignore: close_sinks — lives as long as the test app.
  final StreamController<void> changesController = StreamController<void>.broadcast();

  @override
  Future<int> sdkInt() async => 34;

  @override
  Future<List<Map<Object?, Object?>>> scan(String kind) async {
    scans++;
    if (failWith != null) throw PlatformException(code: failWith!);
    return [...(kind == 'audio' ? audio : video)];
  }

  @override
  Future<Uint8List?> thumbnail(String uri, {int size = 160}) async => null;

  @override
  Stream<void> changes() => changesController.stream;
}

/// A row as MediaLibrary.kt sends it.
Map<String, Object?> row(
  int id,
  String title, {
  String kind = 'audio',
  String folder = 'Music/',
  String? artist,
  String? album,
  int? albumId,
  int durationMs = 180000,
  int sizeBytes = 3000000,
  int dateAddedSec = 1700000000,
}) => {
  'id': id,
  'uri': 'content://media/external/$kind/media/$id',
  'displayName': '$title.${kind == 'audio' ? 'mp3' : 'mp4'}',
  'title': title,
  'folderPath': folder,
  'artist': artist,
  'album': album,
  'albumId': albumId,
  'durationMs': durationMs,
  'sizeBytes': sizeBytes,
  'dateAddedSec': dateAddedSec,
  'mimeType': kind == 'audio' ? 'audio/mpeg' : 'video/mp4',
};

/// An in-memory database that closes cleanly inside widget tests.
AppDatabase testDatabase() => AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));

/// Overrides that replace every phone-only part of the library.
List<Override> libraryOverrides({
  required FakeMediaPermissions permissions,
  required FakeMediaLibraryChannel channel,
  AppDatabase? database,
  bool welcome = false,
}) {
  return [
    // Tests start on Home; welcome: true uses the real first-start check (nothing saved yet → welcome screen).
    if (!welcome) welcomeNeededProvider.overrideWithValue(false),
    mediaPermissionsProvider.overrideWithValue(permissions),
    mediaLibraryChannelProvider.overrideWithValue(channel),
    appDatabaseProvider.overrideWith((ref) {
      final db = database ?? testDatabase(); // made only when a screen needs it, closed with the app
      ref.onDispose(() => unawaited(db.close()));
      return db;
    }),
  ];
}
