import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/platform/media_library_channel.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/services/storage_service.dart';
import '../data/library_rules.dart';
import '../data/media_permissions.dart';

// ---- Building blocks (swapped for fakes in tests) -------------------------------------------------------------

final mediaPermissionsProvider = Provider<MediaPermissions>(
  (ref) => PhoneMediaPermissions(ref.watch(mediaLibraryChannelProvider)),
);

/// One shared "files changed on the phone" stream (Android allows one listener per event channel).
final libraryChangesProvider = Provider<Stream<void>>((ref) => ref.watch(mediaLibraryChannelProvider).changes());

// ---- Permission ------------------------------------------------------------------------------------------------

class LibraryAccessNotifier extends AsyncNotifier<LibraryAccess> {
  LibraryAccessNotifier(this.kind);

  final MediaKind kind;

  MediaPermissions get _permissions => ref.read(mediaPermissionsProvider);

  @override
  Future<LibraryAccess> build() => ref.watch(mediaPermissionsProvider).status(kind);

  /// Shows Android's question. Also used for "Choose more" when only some videos were allowed.
  Future<void> request() async {
    try {
      final result = await _permissions.request(kind);
      if (ref.mounted) state = AsyncData(result);
    } on Exception {
      // Android could not show its question (rare); stay on the explanation so the person can try again.
    }
  }

  /// Called when the person comes back to the app (maybe from the phone settings).
  Future<void> recheck() async {
    final LibraryAccess result;
    try {
      result = await _permissions.status(kind);
    } on Exception {
      return;
    }
    if (!ref.mounted) return;
    // Android cannot tell "blocked" from a plain check, so stay on the "open settings" message until it changes.
    final stillBlocked = state.value == LibraryAccess.blocked && result == LibraryAccess.needsAsk;
    if (!stillBlocked) state = AsyncData(result);
  }

  Future<void> openPhoneSettings() => _permissions.openPhoneSettings();
}

final libraryAccessProvider = AsyncNotifierProvider.family<LibraryAccessNotifier, LibraryAccess, MediaKind>(
  LibraryAccessNotifier.new,
);

bool canRead(LibraryAccess? access) => access == LibraryAccess.granted || access == LibraryAccess.limited;

// ---- Reading the phone's list into the database ----------------------------------------------------------------

@immutable
class LibrarySync {
  const LibrarySync({this.scanning = false, this.scannedOnce = false, this.errorCode});

  final bool scanning;

  /// At least one read finished (until then an empty list means "still looking", not "nothing there").
  final bool scannedOnce;

  /// Set when the last read failed ("no_access", "scan_failed").
  final String? errorCode;
}

class LibrarySyncNotifier extends Notifier<LibrarySync> {
  LibrarySyncNotifier(this.kind);

  final MediaKind kind;
  bool _running = false;
  bool _again = false;

  @override
  LibrarySync build() {
    ref.listen(libraryAccessProvider(kind), (_, next) {
      if (canRead(next.value)) scheduleMicrotask(() => unawaited(refresh()));
    }, fireImmediately: true);
    final sub = ref.watch(libraryChangesProvider).listen((_) {
      if (canRead(ref.read(libraryAccessProvider(kind)).value)) unawaited(refresh());
    }, onError: (Object _) {});
    ref.onDispose(sub.cancel);
    return const LibrarySync();
  }

  /// Reads the phone's list again (pull down to refresh, files changed, access given).
  Future<void> refresh() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    state = LibrarySync(scanning: true, scannedOnce: state.scannedOnce);
    String? error;
    try {
      do {
        _again = false;
        final rows = await ref.read(mediaLibraryChannelProvider).scan(kind.name);
        if (!ref.mounted) return;
        await ref.read(appDatabaseProvider).replaceKind(kind, [for (final r in rows) MediaEntry.fromMap(r, kind)]);
      } while (_again && ref.mounted);
    } on PlatformException catch (e) {
      error = e.code;
    } catch (_) {
      error = 'scan_failed';
    } finally {
      _running = false;
    }
    if (ref.mounted) state = LibrarySync(scannedOnce: true, errorCode: error);
  }
}

final librarySyncProvider = NotifierProvider.family<LibrarySyncNotifier, LibrarySync, MediaKind>(
  LibrarySyncNotifier.new,
);

// ---- Hide rules + sort (Settings → Library) ---------------------------------------------------------------------

@immutable
class LibrarySettings {
  const LibrarySettings({
    this.rules = const HideRules(),
    this.musicSort = SortOrder.music,
    this.videoSort = SortOrder.videos,
  });

  final HideRules rules;
  final SortOrder musicSort;
  final SortOrder videoSort;

  SortOrder sortFor(MediaKind kind) => kind == MediaKind.audio ? musicSort : videoSort;

  LibrarySettings copyWith({HideRules? rules, SortOrder? musicSort, SortOrder? videoSort}) => LibrarySettings(
    rules: rules ?? this.rules,
    musicSort: musicSort ?? this.musicSort,
    videoSort: videoSort ?? this.videoSort,
  );
}

class LibrarySettingsNotifier extends Notifier<LibrarySettings> {
  StorageService get _storage => ref.read(storageServiceProvider);

  @override
  LibrarySettings build() {
    final storage = ref.watch(storageServiceProvider);
    return LibrarySettings(
      rules: HideRules(
        hideShort: storage.getBool(StorageKey.hideShortFiles) ?? true,
        hideVoiceNotes: storage.getBool(StorageKey.hideVoiceNotes) ?? true,
        hiddenFolders: {...?storage.getStringList(StorageKey.hiddenFolders)},
      ),
      musicSort: SortOrder.parse(storage.getString(StorageKey.musicSort), SortOrder.music),
      videoSort: SortOrder.parse(storage.getString(StorageKey.videoSort), SortOrder.videos),
    );
  }

  Future<void> setHideShort(bool value) async {
    state = state.copyWith(rules: state.rules.copyWith(hideShort: value));
    await _storage.setBool(StorageKey.hideShortFiles, value);
  }

  Future<void> setHideVoiceNotes(bool value) async {
    state = state.copyWith(rules: state.rules.copyWith(hideVoiceNotes: value));
    await _storage.setBool(StorageKey.hideVoiceNotes, value);
  }

  Future<void> hideFolder(String folderPath) => _setHidden({...state.rules.hiddenFolders, folderPath});

  Future<void> showFolder(String folderPath) => _setHidden({...state.rules.hiddenFolders}..remove(folderPath));

  Future<void> _setHidden(Set<String> folders) async {
    state = state.copyWith(rules: state.rules.copyWith(hiddenFolders: folders));
    await _storage.setStringList(StorageKey.hiddenFolders, folders.toList()..sort());
  }

  Future<void> setSort(MediaKind kind, SortOrder order) async {
    if (kind == MediaKind.audio) {
      state = state.copyWith(musicSort: order);
      await _storage.setString(StorageKey.musicSort, order.encode());
    } else {
      state = state.copyWith(videoSort: order);
      await _storage.setString(StorageKey.videoSort, order.encode());
    }
  }
}

final librarySettingsProvider = NotifierProvider<LibrarySettingsNotifier, LibrarySettings>(LibrarySettingsNotifier.new);

// ---- What the screens show ---------------------------------------------------------------------------------------

/// Everything remembered for one kind (hidden files included).
final libraryEntriesProvider = StreamProvider.family<List<MediaEntry>, MediaKind>(
  (ref, kind) => ref.watch(appDatabaseProvider).watchKind(kind),
);

/// The list after hide rules and the chosen sort.
final visibleEntriesProvider = Provider.family<AsyncValue<List<MediaEntry>>, MediaKind>((ref, kind) {
  final settings = ref.watch(librarySettingsProvider);
  return ref
      .watch(libraryEntriesProvider(kind))
      .whenData((all) => sortEntries(settings.rules.apply(all), settings.sortFor(kind)));
});

/// How many files the hide rules keep out of view (shown as a hint on the empty screen).
final hiddenCountProvider = Provider.family<int, MediaKind>((ref, kind) {
  final all = ref.watch(libraryEntriesProvider(kind)).value ?? const [];
  final visible = ref.watch(visibleEntriesProvider(kind)).value ?? const [];
  return all.length - visible.length;
});

/// Folders / albums / artists of the visible files.
final mediaGroupsProvider = Provider.family<AsyncValue<List<MediaGroup>>, (MediaKind, GroupType)>((ref, args) {
  final (kind, type) = args;
  return ref.watch(visibleEntriesProvider(kind)).whenData((list) => groupEntries(list, type));
});

// ---- Thumbnails --------------------------------------------------------------------------------------------------

/// Keeps the most recent 300 pictures in memory; asks Android only once per picture and size.
class ThumbnailCache {
  ThumbnailCache(this._channel);

  static const int maxItems = 300;

  final MediaLibraryChannel _channel;
  final LinkedHashMap<String, Uint8List?> _done = LinkedHashMap();
  final Map<String, Future<Uint8List?>> _pending = {};

  static String _key(String uri, int size) => '$size@$uri';

  bool has(String uri, int size) => _done.containsKey(_key(uri, size));
  Uint8List? peek(String uri, int size) => _done[_key(uri, size)];

  Future<Uint8List?> load(String uri, {int size = 160}) {
    final key = _key(uri, size);
    if (_done.containsKey(key)) return SynchronousFuture(_done[key]);
    return _pending[key] ??= _channel.thumbnail(uri, size: size).then((bytes) {
      _pending.remove(key);
      _done[key] = bytes;
      if (_done.length > maxItems) _done.remove(_done.keys.first);
      return bytes;
    });
  }
}

final thumbnailCacheProvider = Provider<ThumbnailCache>(
  (ref) => ThumbnailCache(ref.watch(mediaLibraryChannelProvider)),
);

/// Video folders where a video was really watched (about 10 seconds), newest first — they come first in the Videos tab.
class VideoFolderVisits extends Notifier<List<String>> {
  @override
  List<String> build() => ref.watch(storageServiceProvider).getStringList(StorageKey.videoFolderVisits) ?? const [];

  Future<void> visit(String folder) async {
    state = addVisit(state, folder);
    await ref.read(storageServiceProvider).setStringList(StorageKey.videoFolderVisits, state);
  }
}

final videoFolderVisitsProvider = NotifierProvider<VideoFolderVisits, List<String>>(VideoFolderVisits.new);

/// How the Videos tab sorts its folders (recently watched first, unless the person chose another way).
class VideoFolderSort extends Notifier<FolderSort> {
  @override
  FolderSort build() =>
      FolderSort.values.asNameMap()[ref.watch(storageServiceProvider).getString(StorageKey.videoFolderSort)] ??
      FolderSort.recent;

  Future<void> set(FolderSort sort) async {
    state = sort;
    await ref.read(storageServiceProvider).setString(StorageKey.videoFolderSort, sort.name);
  }
}

final videoFolderSortProvider = NotifierProvider<VideoFolderSort, FolderSort>(VideoFolderSort.new);
