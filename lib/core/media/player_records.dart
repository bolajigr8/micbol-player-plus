/// Saved player things: playlists, "continue where I stopped" points and bookmarks. Pure Dart.
library;

import 'queue_item.dart';

class PlaylistInfo {
  const PlaylistInfo({
    required this.id,
    required this.name,
    required this.count,
    required this.totalMs,
    this.isFavourites = false,
  });

  final int id;
  final String name;
  final int count;

  /// The one "Favourites" list (shown first, can't be renamed).
  final bool isFavourites;

  /// Sum of the known lengths.
  final int totalMs;
}

/// Where someone stopped in a long file.
class ResumePoint {
  const ResumePoint({required this.item, required this.position, required this.duration, required this.updatedAt});

  final QueueItem item;
  final Duration position;
  final Duration duration;
  final DateTime updatedAt;

  Duration get remaining => duration - position;

  /// 0.0 – 1.0 for the progress bar.
  double get fraction =>
      duration.inMilliseconds <= 0 ? 0 : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
}

/// A marked moment in a file, with an optional note ("good part starts here").
class Bookmark {
  const Bookmark({
    required this.id,
    required this.uri,
    required this.title,
    required this.position,
    required this.note,
    required this.createdAt,
  });

  final int id;
  final String uri;
  final String title;
  final Duration position;
  final String note;
  final DateTime createdAt;
}

/// A file the editor saved (S5) — the Cut tab's "My edits" list. Only the list entry; the file is in Music.
class SavedClip {
  const SavedClip({
    required this.id,
    required this.uri,
    required this.name,
    required this.duration,
    required this.sizeBytes,
    required this.createdAt,
    required this.inMusic,
    this.isNotes = false,
    this.folderId,
    this.folderNumber,
  });

  final int id;

  /// content:// address (Android 10+) or the file's path in the app's own folder (Android 7–9).
  final String uri;
  final String name;
  final Duration duration;
  final int sizeBytes;
  final DateTime createdAt;

  /// Saved in Music → MICBOL Player (false: the app's own folder on Android 7–9).
  final bool inMusic;

  /// Made by Notes to audio (D-37).
  final bool isNotes;

  /// Its notes folder and number there (1, 2, 3 …), if any (phone test round 4).
  final int? folderId;
  final int? folderNumber;
}

/// A folder (series) of notes audio, with how many audios it holds and their length together.
class NotesFolder {
  const NotesFolder({required this.id, required this.name, required this.count, required this.length});

  final int id;
  final String name;
  final int count;
  final Duration length;
}
