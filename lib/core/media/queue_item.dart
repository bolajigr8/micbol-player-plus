/// One thing the player can play: a song from the library, a picked file, a playlist entry. Pure Dart.
library;

import 'media_entry.dart';

class QueueItem {
  const QueueItem({
    required this.uri,
    required this.title,
    this.artist,
    this.album,
    this.durationMs,
    this.isVideo = false,
  });

  factory QueueItem.fromEntry(MediaEntry e) => QueueItem(
    uri: e.uri,
    title: e.title,
    artist: e.artist,
    album: e.album,
    durationMs: e.durationMs,
    isVideo: e.kind == MediaKind.video,
  );

  /// content:// address (library, picker). Also the key for resume points, bookmarks and playlists.
  final String uri;
  final String title;
  final String? artist;
  final String? album;

  /// Null when unknown (then the player's own reading is used).
  final int? durationMs;

  /// A video (opens the video screen from "Continue"; the audio player plays only its sound).
  final bool isVideo;

  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);

  QueueItem copyWith({int? durationMs}) => QueueItem(
    uri: uri,
    title: title,
    artist: artist,
    album: album,
    durationMs: durationMs ?? this.durationMs,
    isVideo: isVideo,
  );

  @override
  bool operator ==(Object other) => other is QueueItem && other.uri == uri;

  @override
  int get hashCode => uri.hashCode;

  @override
  String toString() => 'QueueItem($title)';
}
