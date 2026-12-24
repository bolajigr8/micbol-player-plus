/// One audio or video file from the phone's media list (Android MediaStore). Pure Dart — no Flutter imports.
library;

enum MediaKind { audio, video }

class MediaEntry {
  const MediaEntry({
    required this.id,
    required this.kind,
    required this.uri,
    required this.title,
    required this.displayName,
    required this.folderPath,
    this.artist,
    this.album,
    this.albumId,
    this.durationMs,
    this.sizeBytes = 0,
    this.dateAddedSec = 0,
    this.mimeType,
    this.width,
    this.height,
  });

  /// Builds an entry from one row sent by MediaLibrary.kt. Missing values get safe defaults.
  factory MediaEntry.fromMap(Map<Object?, Object?> map, MediaKind kind) {
    final displayName = (map['displayName'] as String?)?.trim() ?? '';
    final rawTitle = (map['title'] as String?)?.trim() ?? '';
    final duration = (map['durationMs'] as num?)?.toInt();
    return MediaEntry(
      id: (map['id'] as num?)?.toInt() ?? 0,
      kind: kind,
      uri: map['uri'] as String? ?? '',
      title: rawTitle.isNotEmpty ? rawTitle : _withoutExtension(displayName),
      displayName: displayName,
      folderPath: map['folderPath'] as String? ?? '',
      artist: _known(map['artist'] as String?),
      album: _known(map['album'] as String?),
      albumId: (map['albumId'] as num?)?.toInt(),
      durationMs: duration != null && duration > 0 ? duration : null,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      dateAddedSec: (map['dateAddedSec'] as num?)?.toInt() ?? 0,
      mimeType: map['mimeType'] as String?,
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
    );
  }

  /// MediaStore row id (unique per [kind]).
  final int id;
  final MediaKind kind;

  /// content:// address. Never a file path (privacy + Android 10+ rules).
  final String uri;
  final String title;
  final String displayName;

  /// Folder relative to the phone storage, ending in "/", e.g. "Music/WhatsApp Audio/". Empty = storage root.
  final String folderPath;
  final String? artist;
  final String? album;
  final int? albumId;

  /// Null when Android does not know the length.
  final int? durationMs;
  final int sizeBytes;
  final int dateAddedSec;
  final String? mimeType;
  final int? width;
  final int? height;

  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);
  DateTime get dateAdded => DateTime.fromMillisecondsSinceEpoch(dateAddedSec * 1000);

  /// Last part of [folderPath], e.g. "WhatsApp Audio". Empty folder path → "".
  String get folderName => folderNameOf(folderPath);

  /// True for WhatsApp (and WhatsApp Business) voice notes, which live in a weekly sub-folder of "… Voice Notes".
  bool get isVoiceNote => folderPath.toLowerCase().contains('voice notes/');

  /// A stable key that is unique across audio and video.
  String get key => '${kind.name}:$id';

  @override
  bool operator ==(Object other) => other is MediaEntry && other.kind == kind && other.id == id && other.uri == uri;

  @override
  int get hashCode => Object.hash(kind, id, uri);

  static String? _known(String? value) {
    final v = value?.trim();
    if (v == null || v.isEmpty || v == '<unknown>') return null;
    return v;
  }

  static String _withoutExtension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}

/// "Music/WhatsApp Audio/" → "WhatsApp Audio". "" → "".
String folderNameOf(String folderPath) {
  final parts = folderPath.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? '' : parts.last;
}
