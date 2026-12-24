import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/core/database/app_database.dart';
import 'package:micbol_player/core/media/media_entry.dart';
import 'package:micbol_player/core/media/queue_item.dart';
import 'package:sqlite3/sqlite3.dart';

import '../helpers/fake_library.dart';

QueueItem q(String t, {int ms = 60000}) => QueueItem(uri: 'content://$t', title: t, durationMs: ms);

void main() {
  test('an S2 database (version 1) is updated: the media list is kept, new tables work', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    // The exact table S2 created, with one remembered song, marked as version 1.
    final raw = sqlite3.open(file.path);
    raw
      ..execute('''
        CREATE TABLE "media_items" ("id" INTEGER NOT NULL, "kind" TEXT NOT NULL, "uri" TEXT NOT NULL,
          "title" TEXT NOT NULL, "display_name" TEXT NOT NULL, "folder_path" TEXT NOT NULL, "artist" TEXT NULL,
          "album" TEXT NULL, "album_id" INTEGER NULL, "duration_ms" INTEGER NULL, "size_bytes" INTEGER NOT NULL,
          "date_added_sec" INTEGER NOT NULL, "mime_type" TEXT NULL, "width" INTEGER NULL, "height" INTEGER NULL,
          PRIMARY KEY ("kind", "id"));''')
      ..execute(
        "INSERT INTO media_items VALUES (1, 'audio', 'content://x/1', 'Old song', 'old.mp3', 'Music/', NULL, NULL, "
        'NULL, 200000, 1000, 1700000000, NULL, NULL, NULL);',
      )
      ..execute('PRAGMA user_version = 1;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    final songs = await db.allOfKind(MediaKind.audio);
    expect(songs.single.title, 'Old song');
    final id = await db.createPlaylist('Kept');
    await db.addToPlaylist(id, [q('a')]);
    expect((await db.watchPlaylists().first).single.count, 1);
  });

  test('an S3 database (version 2) gets the video mark; saved places are kept as audio', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    // Make a real v3 file, then turn it back into the exact v2 shape S3 shipped.
    final first = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    await first.saveResumePoint(q('Talk', ms: 3600000), const Duration(minutes: 12), const Duration(hours: 1));
    await first.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('ALTER TABLE play_positions DROP COLUMN is_video;')
      ..execute('ALTER TABLE playlists DROP COLUMN is_favourites;')
      ..execute('ALTER TABLE playlist_entries DROP COLUMN is_video;')
      ..execute('PRAGMA user_version = 2;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    final kept = (await db.watchResumePoints().first).single;
    expect(kept.item.title, 'Talk');
    expect(kept.position, const Duration(minutes: 12));
    expect(kept.item.isVideo, isFalse);

    await db.saveResumePoint(
      const QueueItem(uri: 'content://v', title: 'Film', durationMs: 5400000, isVideo: true),
      const Duration(minutes: 30),
      const Duration(minutes: 90),
    );
    final film = (await db.watchResumePoints().first).firstWhere((p) => p.item.title == 'Film');
    expect(film.item.isVideo, isTrue);
  });

  test('playlists: create, add in order, reorder, remove, totals, delete removes its songs', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final id = await db.createPlaylist('Sunday');
    await db.addToPlaylist(id, [q('a', ms: 1000), q('b', ms: 2000)]);
    await db.addToPlaylist(id, [q('c', ms: 3000), q('a', ms: 1000)]);

    var rows = await db.watchPlaylistItems(id).first;
    expect([for (final r in rows) r.$2.title], ['a', 'b', 'c', 'a'], reason: 'the same song may be in twice');
    final info = (await db.watchPlaylists().first).single;
    expect(info.count, 4);
    expect(info.totalMs, 7000);

    await db.reorderPlaylist([rows[2].$1, rows[0].$1, rows[1].$1, rows[3].$1]);
    rows = await db.watchPlaylistItems(id).first;
    expect([for (final r in rows) r.$2.title], ['c', 'a', 'b', 'a']);

    await db.removePlaylistEntry(rows.first.$1);
    expect((await db.watchPlaylistItems(id).first).length, 3);

    await db.renamePlaylist(id, 'Sunday mix');
    expect(await db.watchPlaylistName(id).first, 'Sunday mix');

    await db.deletePlaylist(id);
    expect(await db.watchPlaylists().first, isEmpty);
    expect(await db.watchPlaylistItems(id).first, isEmpty, reason: 'songs of a deleted playlist go too');
  });

  test('playlists are listed by name, any capitals; an empty playlist counts 0', () async {
    final db = testDatabase();
    addTearDown(db.close);
    await db.createPlaylist('zumba');
    await db.createPlaylist('Afro');
    await db.createPlaylist('bedtime');
    final lists = await db.watchPlaylists().first;
    expect([for (final l in lists) l.name], ['Afro', 'bedtime', 'zumba']);
    expect(lists.first.count, 0);
    expect(lists.first.totalMs, 0);
  });

  test('resume points: newest first, one per file, cleared', () async {
    final db = testDatabase();
    addTearDown(db.close);
    var now = 1000;
    db.clock = () => now;
    await db.saveResumePoint(q('talk1', ms: 3600000), const Duration(minutes: 5), const Duration(hours: 1));
    now = 2000;
    await db.saveResumePoint(q('talk2', ms: 3600000), const Duration(minutes: 9), const Duration(hours: 1));
    now = 3000;
    await db.saveResumePoint(q('talk1', ms: 3600000), const Duration(minutes: 7), const Duration(hours: 1));

    final points = await db.watchResumePoints().first;
    expect([for (final p in points) p.item.title], ['talk1', 'talk2']);
    expect(points.first.position, const Duration(minutes: 7));
    expect(points.first.remaining, const Duration(minutes: 53));

    await db.clearResumePoint('content://talk1');
    expect((await db.watchResumePoints().first).single.item.title, 'talk2');
  });

  test('bookmarks: time order, note edit, delete', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final talk = q('talk');
    final late = await db.addBookmark(talk, const Duration(minutes: 30));
    await db.addBookmark(talk, const Duration(minutes: 2), note: 'intro');
    await db.updateBookmarkNote(late, 'main point');
    var marks = await db.watchBookmarks(talk.uri).first;
    expect([for (final m in marks) m.note], ['intro', 'main point']);
    await db.deleteBookmark(late);
    marks = await db.watchBookmarks(talk.uri).first;
    expect(marks.single.note, 'intro');
    expect(await db.watchBookmarks('content://other').first, isEmpty);
  });

  test('an S4 database (version 3) gets the My edits list; everything else is kept', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    final first = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    await first.addBookmark(q('Talk'), const Duration(minutes: 3), note: 'kept');
    await first.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('DROP TABLE saved_clips;')
      ..execute('ALTER TABLE playlists DROP COLUMN is_favourites;')
      ..execute('ALTER TABLE playlist_entries DROP COLUMN is_video;')
      ..execute('PRAGMA user_version = 3;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    expect((await db.watchBookmarks('content://Talk').first).single.note, 'kept');
    await db.addSavedClip(
      uri: 'content://clip',
      name: 'Talk (part)',
      duration: const Duration(seconds: 90),
      sizeBytes: 700000,
      inMusic: true,
    );
    expect((await db.watchSavedClips().first).single.name, 'Talk (part)');
  });

  test('My edits: newest first, removing takes it off the list only', () async {
    final db = testDatabase();
    addTearDown(db.close);
    var now = 1000;
    db.clock = () => now++;
    final a = await db.addSavedClip(
      uri: 'content://a',
      name: 'First',
      duration: const Duration(seconds: 5),
      sizeBytes: 10,
      inMusic: true,
    );
    await db.addSavedClip(
      uri: '/storage/x/Second.m4a',
      name: 'Second',
      duration: const Duration(minutes: 2),
      sizeBytes: 20,
      inMusic: false,
    );
    var list = await db.watchSavedClips().first;
    expect([for (final c in list) c.name], ['Second', 'First']);
    expect(list.first.inMusic, isFalse);
    expect(list.first.duration, const Duration(minutes: 2));
    await db.removeSavedClip(a);
    list = await db.watchSavedClips().first;
    expect(list.single.name, 'Second');
  });

  test('a version 5 database gets Notes to audio (v6); saved cuts are kept', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    final first = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    await first.addSavedClip(uri: 'content://cut', name: 'Cut', duration: const Duration(seconds: 5), sizeBytes: 10, inMusic: true);
    await first.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_id;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_number;')
      ..execute('DROP TABLE notes_folders;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN is_notes;')
      ..execute('PRAGMA user_version = 5;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    expect((await db.watchSavedClips().first).single.isNotes, isFalse);
    await db.addSavedClip(
      uri: 'content://notes',
      name: 'Faith',
      duration: const Duration(minutes: 3),
      sizeBytes: 20,
      inMusic: true,
      isNotes: true,
    );
    expect((await db.watchSavedClips(notes: true).first).single.name, 'Faith');
    expect((await db.watchSavedClips(notes: false).first).single.name, 'Cut');
    expect(await db.watchSavedClips().first, hasLength(2));
  });

  test('a version 6 database gets notes folders (v7); notes audio is kept without a folder', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    final first = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    await first.addSavedClip(
      uri: 'content://notes',
      name: 'Faith',
      duration: const Duration(minutes: 3),
      sizeBytes: 20,
      inMusic: true,
      isNotes: true,
    );
    await first.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_id;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_number;')
      ..execute('DROP TABLE notes_folders;')
      ..execute('PRAGMA user_version = 6;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    final kept = (await db.watchSavedClips(notes: true).first).single;
    expect(kept.name, 'Faith');
    expect(kept.folderId, isNull);
    expect(await db.watchNotesFolders().first, isEmpty);
  });

  test('notes folders: new, same name gets (2), audios in order with totals, removing keeps the audio', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final a = await db.addNotesFolder('An enemy called average');
    final b = await db.addNotesFolder('an enemy called average');
    expect((await db.watchNotesFolders().first).map((f) => f.name), [
      'an enemy called average (2)',
      'An enemy called average',
    ]);
    expect(await db.nextFolderNumber(a), 1);
    for (final (n, name) in [(2, 'Two'), (1, 'One')]) {
      await db.addSavedClip(
        uri: 'content://$name',
        name: name,
        duration: const Duration(minutes: 5),
        sizeBytes: 1,
        inMusic: true,
        isNotes: true,
        folderId: a,
        folderNumber: n,
      );
    }
    expect(await db.nextFolderNumber(a), 3);
    expect((await db.watchFolderClips(a).first).map((c) => c.name), ['One', 'Two']);
    final folders = {for (final f in await db.watchNotesFolders().first) f.id: f};
    expect(folders[a]!.count, 2);
    expect(folders[a]!.length, const Duration(minutes: 10));
    expect(folders[b]!.count, 0);
    await db.renameNotesFolder(b, 'Faith');
    await db.removeNotesFolder(a);
    expect((await db.watchNotesFolders().first).single.name, 'Faith');
    expect((await db.watchSavedClips(notes: true).first), hasLength(2)); // the audio stays
  });

  test('a version 4 database gets videos in playlists and Favourites; playlists are kept', () async {
    final dir = await Directory.systemTemp.createTemp('micbol_db');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/library.sqlite');

    final first = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    final id = await first.createPlaylist('Sunday');
    await first.addToPlaylist(id, [q('Sermon')]);
    await first.close();
    final raw = sqlite3.open(file.path);
    raw
      ..execute('ALTER TABLE playlists DROP COLUMN is_favourites;')
      ..execute('ALTER TABLE playlist_entries DROP COLUMN is_video;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_id;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN folder_number;')
      ..execute('DROP TABLE notes_folders;')
      ..execute('ALTER TABLE saved_clips DROP COLUMN is_notes;')
      ..execute('PRAGMA user_version = 4;');
    raw.close();

    final db = AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
    addTearDown(db.close);
    final kept = (await db.watchPlaylists().first).single;
    expect(kept.name, 'Sunday');
    expect((await db.watchPlaylistItems(kept.id).first).single.$2.isVideo, isFalse);

    const film = QueueItem(uri: 'content://film', title: 'Film', isVideo: true);
    await db.addToPlaylist(kept.id, [film]);
    expect((await db.watchPlaylistItems(kept.id).first).last.$2.isVideo, isTrue);

    expect(await db.toggleFavourite(film, listName: 'Favourites'), isTrue);
    expect(await db.watchIsFavourite('content://film').first, isTrue);
    final lists = await db.watchPlaylists().first;
    expect(lists.first.isFavourites, isTrue, reason: 'Favourites is listed first');
    expect(lists.first.name, 'Favourites');
    expect(await db.toggleFavourite(film, listName: 'Favourites'), isFalse);
    expect(await db.watchIsFavourite('content://film').first, isFalse);
    expect((await db.watchPlaylists().first).where((l) => l.isFavourites), hasLength(1), reason: 'made only once');
  });

  test('a deleted file leaves playlists, bookmarks and saved places', () async {
    final db = testDatabase();
    addTearDown(db.close);
    final id = await db.createPlaylist('Mix');
    await db.addToPlaylist(id, [q('Gone'), q('Stays')]);
    await db.addBookmark(q('Gone'), const Duration(minutes: 1));
    await db.saveResumePoint(q('Gone', ms: 3600000), const Duration(minutes: 12), const Duration(hours: 1));
    await db.forgetUri('content://Gone');
    expect([for (final r in await db.watchPlaylistItems(id).first) r.$2.title], ['Stays']);
    expect(await db.watchBookmarks('content://Gone').first, isEmpty);
    expect(await db.watchResumePoints().first, isEmpty);
  });
}
