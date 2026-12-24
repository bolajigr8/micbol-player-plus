import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../media/media_entry.dart';
import '../media/player_records.dart';
import '../media/queue_item.dart';

part 'app_database.g.dart';

/// The app's one database, in its private folder (removed when the app is uninstalled). Never holds file contents.
/// v1 (S2): the remembered media list. v2 (S3): playlists, resume points, bookmarks. v3 (S4): videos resume.
/// v4 (S5): the editor's "My edits" list. v5 (phone test round 1): videos in playlists + the Favourites list.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.onPhone();
  ref.onDispose(db.close);
  return db;
});

/// The remembered media list, so Music and Videos open instantly; refreshed from the phone after each open.
@DataClassName('MediaRow')
class MediaItems extends Table {
  IntColumn get id => integer()();
  TextColumn get kind => textEnum<MediaKind>()();
  TextColumn get uri => text()();
  TextColumn get title => text()();
  TextColumn get displayName => text()();
  TextColumn get folderPath => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  IntColumn get albumId => integer().nullable()();
  IntColumn get durationMs => integer().nullable()();
  IntColumn get sizeBytes => integer()();
  IntColumn get dateAddedSec => integer()();
  TextColumn get mimeType => text().nullable()();
  IntColumn get width => integer().nullable()();
  IntColumn get height => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {kind, id};
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  IntColumn get createdAtMs => integer()();

  /// v5: the one "Favourites" list (made the first time a heart is tapped).
  BoolColumn get isFavourites => boolean().withDefault(const Constant(false))();
}

/// Songs of a playlist. Title etc. are copied in, so the playlist still reads well if the file moves.
@DataClassName('PlaylistEntryRow')
class PlaylistEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get playlistId => integer().references(Playlists, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  TextColumn get uri => text()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  IntColumn get durationMs => integer().nullable()();

  /// v5: playlists hold videos too (they open in the video player).
  BoolColumn get isVideo => boolean().withDefault(const Constant(false))();
}

@DataClassName('PlayPositionRow')
class PlayPositions extends Table {
  TextColumn get uri => text()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  IntColumn get positionMs => integer()();
  IntColumn get durationMs => integer()();
  IntColumn get updatedAtMs => integer()();

  /// v3 (S4): videos also remember where they stopped.
  BoolColumn get isVideo => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {uri};
}

@DataClassName('BookmarkRow')
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uri => text()();
  TextColumn get title => text()();
  IntColumn get positionMs => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  IntColumn get createdAtMs => integer()();
}

/// Files the editor saved (v4, S5).
@DataClassName('SavedClipRow')
class SavedClips extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uri => text()();
  TextColumn get name => text()();
  IntColumn get durationMs => integer()();
  IntColumn get sizeBytes => integer()();
  IntColumn get createdAtMs => integer()();
  BoolColumn get inMusic => boolean().withDefault(const Constant(true))();

  /// Made by Notes to audio (D-37), not cut from a file. Added in v6.
  BoolColumn get isNotes => boolean().withDefault(const Constant(false))();

  /// The notes folder it belongs to and its number there (1, 2, 3 …). Added in v7 (phone test round 4).
  IntColumn get folderId => integer().nullable()();
  IntColumn get folderNumber => integer().nullable()();
}

/// A folder (a series) of notes audio, e.g. "An enemy called average" (phone test round 4). Added in v7.
@DataClassName('NotesFolderRow')
class NotesFolders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  IntColumn get createdAtMs => integer()();
}

@DriftDatabase(tables: [MediaItems, Playlists, PlaylistEntries, PlayPositions, Bookmarks, SavedClips, NotesFolders])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// The real file. The name stays "library.sqlite" so the S2 list is kept when updating.
  factory AppDatabase.onPhone() => AppDatabase(
    LazyDatabase(() async {
      final dir = await getApplicationSupportDirectory();
      return NativeDatabase.createInBackground(File(p.join(dir.path, 'library.sqlite')));
    }),
  );

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(playlists);
        await m.createTable(playlistEntries);
        await m.createTable(playPositions);
        await m.createTable(bookmarks);
      }
      // A v1 database got the whole v3 play_positions table just above.
      if (from == 2) await m.addColumn(playPositions, playPositions.isVideo);
      if (from < 4) await m.createTable(savedClips);
      if (from >= 2 && from < 5) {
        // v1 got the v5 playlist tables whole (createTable above).
        await m.addColumn(playlists, playlists.isFavourites);
        await m.addColumn(playlistEntries, playlistEntries.isVideo);
      }
      // v1–v3 got the whole v6 saved_clips table above.
      if (from >= 4 && from < 6) await m.addColumn(savedClips, savedClips.isNotes);
      if (from >= 4 && from < 7) {
        await m.addColumn(savedClips, savedClips.folderId);
        await m.addColumn(savedClips, savedClips.folderNumber);
      }
      if (from < 7) await m.createTable(notesFolders);
    },
    beforeOpen: (_) async => customStatement('PRAGMA foreign_keys = ON'),
  );

  // ---- Media list (S2) -------------------------------------------------------------------------------------

  /// Live list of one kind; updates by itself after [replaceKind].
  Stream<List<MediaEntry>> watchKind(MediaKind kind) =>
      (select(mediaItems)..where((t) => t.kind.equalsValue(kind))).map(_toEntry).watch();

  Future<List<MediaEntry>> allOfKind(MediaKind kind) =>
      (select(mediaItems)..where((t) => t.kind.equalsValue(kind))).map(_toEntry).get();

  /// Replaces the remembered list of one kind with a fresh scan, in one step (nobody sees a half list).
  Future<void> replaceKind(MediaKind kind, List<MediaEntry> entries) => transaction(() async {
    await (delete(mediaItems)..where((t) => t.kind.equalsValue(kind))).go();
    await batch((b) => b.insertAll(mediaItems, [for (final e in entries) _toCompanion(e)]));
  });

  // ---- Playlists (S3) --------------------------------------------------------------------------------------

  Stream<List<PlaylistInfo>> watchPlaylists() {
    final count = playlistEntries.id.count();
    final total = playlistEntries.durationMs.sum();
    final query =
        select(playlists).join([leftOuterJoin(playlistEntries, playlistEntries.playlistId.equalsExp(playlists.id))])
          ..addColumns([count, total])
          ..groupBy([playlists.id])
          ..orderBy([
            OrderingTerm.desc(playlists.isFavourites),
            OrderingTerm.asc(playlists.name.collate(Collate.noCase)),
          ]);
    return query
        .map(
          (r) => PlaylistInfo(
            id: r.readTable(playlists).id,
            name: r.readTable(playlists).name,
            count: r.read(count) ?? 0,
            totalMs: r.read(total) ?? 0,
            isFavourites: r.readTable(playlists).isFavourites,
          ),
        )
        .watch();
  }

  /// A file was deleted from the phone: take it out of playlists, bookmarks and "continue" points.
  Future<void> forgetUri(String uri) => transaction(() async {
    await (delete(playlistEntries)..where((t) => t.uri.equals(uri))).go();
    await (delete(bookmarks)..where((t) => t.uri.equals(uri))).go();
    await (delete(playPositions)..where((t) => t.uri.equals(uri))).go();
  });

  // ---- Favourites (v5) ----

  /// The Favourites list's id; made the first time it is needed.
  Future<int> favouritesId(String name) => transaction(() async {
    final row = await (select(playlists)..where((t) => t.isFavourites.equals(true))).getSingleOrNull();
    if (row != null) return row.id;
    return into(playlists)
        .insert(PlaylistsCompanion.insert(name: name, createdAtMs: _now(), isFavourites: const Value(true)));
  });

  /// Is [uri] in Favourites? Updates by itself.
  Stream<bool> watchIsFavourite(String uri) => _favouriteQuery(uri).watch().map((rows) => rows.isNotEmpty);

  /// Is [uri] in Favourites? Read once.
  Future<bool> isFavourite(String uri) async => (await _favouriteQuery(uri).get()).isNotEmpty;

  JoinedSelectStatement<HasResultSet, dynamic> _favouriteQuery(String uri) =>
      select(playlistEntries).join([innerJoin(playlists, playlists.id.equalsExp(playlistEntries.playlistId))])
        ..where(playlists.isFavourites.equals(true) & playlistEntries.uri.equals(uri));

  /// Adds [item] to Favourites, or takes it out when it is already there. Returns true when it is now a favourite.
  Future<bool> toggleFavourite(QueueItem item, {required String listName}) => transaction(() async {
    final id = await favouritesId(listName);
    final removed = await (delete(
      playlistEntries,
    )..where((t) => t.playlistId.equals(id) & t.uri.equals(item.uri))).go();
    if (removed > 0) return false;
    await addToPlaylist(id, [item]);
    return true;
  });

  Future<int> createPlaylist(String name) =>
      into(playlists).insert(PlaylistsCompanion.insert(name: name, createdAtMs: _now()));

  Future<void> renamePlaylist(int id, String name) =>
      (update(playlists)..where((t) => t.id.equals(id))).write(PlaylistsCompanion(name: Value(name)));

  Future<void> deletePlaylist(int id) => (delete(playlists)..where((t) => t.id.equals(id))).go();

  Stream<String?> watchPlaylistName(int id) =>
      (select(playlists)..where((t) => t.id.equals(id))).map((r) => r.name).watchSingleOrNull();

  /// Songs in playlist order. Each row keeps its own id so the same song can be in a list twice.
  Stream<List<(int, QueueItem)>> watchPlaylistItems(int playlistId) =>
      (select(playlistEntries)
            ..where((t) => t.playlistId.equals(playlistId))
            ..orderBy([(t) => OrderingTerm.asc(t.position), (t) => OrderingTerm.asc(t.id)]))
          .map(
            (r) => (
              r.id,
              QueueItem(
                uri: r.uri,
                title: r.title,
                artist: r.artist,
                album: r.album,
                durationMs: r.durationMs,
                isVideo: r.isVideo,
              ),
            ),
          )
          .watch();

  Future<void> addToPlaylist(int playlistId, List<QueueItem> items) => transaction(() async {
    final last = playlistEntries.position.max();
    final row =
        await (selectOnly(playlistEntries)
              ..addColumns([last])
              ..where(playlistEntries.playlistId.equals(playlistId)))
            .getSingle();
    var next = (row.read(last) ?? -1) + 1;
    await batch(
      (b) => b.insertAll(playlistEntries, [
        for (final item in items)
          PlaylistEntriesCompanion.insert(
            playlistId: playlistId,
            position: next++,
            uri: item.uri,
            title: item.title,
            artist: Value(item.artist),
            album: Value(item.album),
            durationMs: Value(item.durationMs),
            isVideo: Value(item.isVideo),
          ),
      ]),
    );
  });

  Future<void> removePlaylistEntry(int entryId) => (delete(playlistEntries)..where((t) => t.id.equals(entryId))).go();

  /// Saves a new order (the entry ids in their new order).
  Future<void> reorderPlaylist(List<int> entryIds) => batch((b) {
    for (var i = 0; i < entryIds.length; i++) {
      b.update(playlistEntries, PlaylistEntriesCompanion(position: Value(i)), where: (t) => t.id.equals(entryIds[i]));
    }
  });

  // ---- Resume points (S3) ----------------------------------------------------------------------------------

  Future<void> saveResumePoint(QueueItem item, Duration position, Duration duration) =>
      into(playPositions).insertOnConflictUpdate(
        PlayPositionsCompanion.insert(
          uri: item.uri,
          title: item.title,
          artist: Value(item.artist),
          positionMs: position.inMilliseconds,
          durationMs: duration.inMilliseconds,
          updatedAtMs: _now(),
          isVideo: Value(item.isVideo),
        ),
      );

  Future<void> clearResumePoint(String uri) => (delete(playPositions)..where((t) => t.uri.equals(uri))).go();

  Future<Map<String, Duration>> resumePositions(Iterable<String> uris) async {
    final list = uris.toSet().toList();
    if (list.isEmpty) return const {};
    final rows = await (select(playPositions)..where((t) => t.uri.isIn(list))).get();
    return {for (final r in rows) r.uri: Duration(milliseconds: r.positionMs)};
  }

  /// Saved points of all videos (uri → place), for the thin progress bars in the video lists.
  Stream<Map<String, Duration>> watchVideoPositions() => (select(playPositions)..where((t) => t.isVideo.equals(true)))
      .watch()
      .map((rows) => {for (final r in rows) r.uri: Duration(milliseconds: r.positionMs)});

  /// Newest first, for Home → "Continue listening".
  Stream<List<ResumePoint>> watchResumePoints({int limit = 10}) =>
      (select(playPositions)
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAtMs)])
            ..limit(limit))
          .map(
            (r) => ResumePoint(
              item: QueueItem(
                uri: r.uri,
                title: r.title,
                artist: r.artist,
                durationMs: r.durationMs,
                isVideo: r.isVideo,
              ),
              position: Duration(milliseconds: r.positionMs),
              duration: Duration(milliseconds: r.durationMs),
              updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAtMs),
            ),
          )
          .watch();

  // ---- Bookmarks (S3) --------------------------------------------------------------------------------------

  Future<int> addBookmark(QueueItem item, Duration position, {String note = ''}) => into(bookmarks).insert(
    BookmarksCompanion.insert(
      uri: item.uri,
      title: item.title,
      positionMs: position.inMilliseconds,
      note: Value(note),
      createdAtMs: _now(),
    ),
  );

  Future<void> updateBookmarkNote(int id, String note) =>
      (update(bookmarks)..where((t) => t.id.equals(id))).write(BookmarksCompanion(note: Value(note)));

  Future<void> deleteBookmark(int id) => (delete(bookmarks)..where((t) => t.id.equals(id))).go();

  /// Bookmarks of one file in time order.
  Stream<List<Bookmark>> watchBookmarks(String uri) =>
      (select(bookmarks)
            ..where((t) => t.uri.equals(uri))
            ..orderBy([(t) => OrderingTerm.asc(t.positionMs)]))
          .map(
            (r) => Bookmark(
              id: r.id,
              uri: r.uri,
              title: r.title,
              position: Duration(milliseconds: r.positionMs),
              note: r.note,
              createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
            ),
          )
          .watch();

  /// Places of the bookmarks of one file (id → place), read once.
  Future<Map<int, Duration>> bookmarkPlaces(String uri) async {
    final rows = await (select(bookmarks)..where((t) => t.uri.equals(uri))).get();
    return {for (final r in rows) r.id: Duration(milliseconds: r.positionMs)};
  }

  // ---- My edits (S5) ---------------------------------------------------------------------------------------

  Future<int> addSavedClip({
    required String uri,
    required String name,
    required Duration duration,
    required int sizeBytes,
    required bool inMusic,
    bool isNotes = false,
    int? folderId,
    int? folderNumber,
  }) => into(savedClips).insert(
    SavedClipsCompanion.insert(
      uri: uri,
      name: name,
      durationMs: duration.inMilliseconds,
      sizeBytes: sizeBytes,
      createdAtMs: _now(),
      inMusic: Value(inMusic),
      isNotes: Value(isNotes),
      folderId: Value(folderId),
      folderNumber: Value(folderNumber),
    ),
  );

  /// Takes it off the list only; the saved file stays on the phone.
  Future<void> removeSavedClip(int id) => (delete(savedClips)..where((t) => t.id.equals(id))).go();

  /// Newest first. [notes]: only audio made by Notes to audio (true), only cuts (false), or both (null).
  /// [looseOnly]: only audio that is in no notes folder.
  Stream<List<SavedClip>> watchSavedClips({int limit = 100, bool? notes, bool looseOnly = false}) =>
      (select(savedClips)
            ..where((t) => notes == null ? const Constant(true) : t.isNotes.equals(notes))
            ..where((t) => looseOnly ? t.folderId.isNull() : const Constant(true))
            ..orderBy([(t) => OrderingTerm.desc(t.createdAtMs), (t) => OrderingTerm.desc(t.id)])
            ..limit(limit))
          .map(
            (r) => SavedClip(
              id: r.id,
              uri: r.uri,
              name: r.name,
              duration: Duration(milliseconds: r.durationMs),
              sizeBytes: r.sizeBytes,
              createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
              inMusic: r.inMusic,
              isNotes: r.isNotes,
              folderId: r.folderId,
              folderNumber: r.folderNumber,
            ),
          )
          .watch();

  // ---- Notes folders (phone test round 4) ------------------------------------------------------------------

  /// A new folder; a name already used gets " (2)", " (3)" … Returns its id.
  Future<int> addNotesFolder(String name) async {
    final taken = {for (final f in await select(notesFolders).get()) f.name.toLowerCase()};
    var use = name.trim();
    for (var n = 2; taken.contains(use.toLowerCase()); n++) {
      use = '${name.trim()} ($n)';
    }
    return into(notesFolders).insert(NotesFoldersCompanion.insert(name: use, createdAtMs: _now()));
  }

  Future<void> renameNotesFolder(int id, String name) =>
      (update(notesFolders)..where((t) => t.id.equals(id))).write(NotesFoldersCompanion(name: Value(name.trim())));

  /// Takes the folder off the list; its audio stays on the phone and in "My notes audio" without a folder.
  Future<void> removeNotesFolder(int id) => transaction(() async {
    await (update(savedClips)..where((t) => t.folderId.equals(id))).write(
      const SavedClipsCompanion(folderId: Value(null), folderNumber: Value(null)),
    );
    await (delete(notesFolders)..where((t) => t.id.equals(id))).go();
  });

  /// Newest folder first, each with how many audios it has and how long they are together.
  Stream<List<NotesFolder>> watchNotesFolders() {
    final count = savedClips.id.count();
    final length = savedClips.durationMs.sum();
    final query = select(notesFolders).join([leftOuterJoin(savedClips, savedClips.folderId.equalsExp(notesFolders.id))])
      ..addColumns([count, length])
      ..groupBy([notesFolders.id])
      ..orderBy([OrderingTerm.desc(notesFolders.createdAtMs), OrderingTerm.desc(notesFolders.id)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          NotesFolder(
            id: r.readTable(notesFolders).id,
            name: r.readTable(notesFolders).name,
            count: r.read(count) ?? 0,
            length: Duration(milliseconds: r.read(length) ?? 0),
          ),
      ],
    );
  }

  /// One folder, read once (a new folder has no audio yet: count 0).
  Future<NotesFolder?> notesFolderById(int id) async {
    final row = await (select(notesFolders)..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : NotesFolder(id: row.id, name: row.name, count: 0, length: Duration.zero);
  }

  /// The audios of one folder, in their order (1, 2, 3 …).
  Stream<List<SavedClip>> watchFolderClips(int folderId) =>
      (select(savedClips)
            ..where((t) => t.folderId.equals(folderId))
            ..orderBy([(t) => OrderingTerm.asc(t.folderNumber), (t) => OrderingTerm.asc(t.id)]))
          .map(
            (r) => SavedClip(
              id: r.id,
              uri: r.uri,
              name: r.name,
              duration: Duration(milliseconds: r.durationMs),
              sizeBytes: r.sizeBytes,
              createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAtMs),
              inMusic: r.inMusic,
              isNotes: r.isNotes,
              folderId: r.folderId,
              folderNumber: r.folderNumber,
            ),
          )
          .watch();

  /// The number the next audio in the folder gets.
  Future<int> nextFolderNumber(int folderId) async {
    final most = savedClips.folderNumber.max();
    final row =
        await (selectOnly(savedClips)
              ..addColumns([most])
              ..where(savedClips.folderId.equals(folderId)))
            .getSingle();
    return (row.read(most) ?? 0) + 1;
  }

  // ---- Helpers ---------------------------------------------------------------------------------------------

  /// Tests replace the clock.
  int Function() clock = () => DateTime.now().millisecondsSinceEpoch;
  int _now() => clock();

  static MediaEntry _toEntry(MediaRow r) => MediaEntry(
    id: r.id,
    kind: r.kind,
    uri: r.uri,
    title: r.title,
    displayName: r.displayName,
    folderPath: r.folderPath,
    artist: r.artist,
    album: r.album,
    albumId: r.albumId,
    durationMs: r.durationMs,
    sizeBytes: r.sizeBytes,
    dateAddedSec: r.dateAddedSec,
    mimeType: r.mimeType,
    width: r.width,
    height: r.height,
  );

  static MediaItemsCompanion _toCompanion(MediaEntry e) => MediaItemsCompanion.insert(
    id: e.id,
    kind: e.kind,
    uri: e.uri,
    title: e.title,
    displayName: e.displayName,
    folderPath: e.folderPath,
    artist: Value(e.artist),
    album: Value(e.album),
    albumId: Value(e.albumId),
    durationMs: Value(e.durationMs),
    sizeBytes: e.sizeBytes,
    dateAddedSec: e.dateAddedSec,
    mimeType: Value(e.mimeType),
    width: Value(e.width),
    height: Value(e.height),
  );
}
