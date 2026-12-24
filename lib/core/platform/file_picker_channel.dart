import 'package:flutter/services.dart';

import 'media_job.dart';

/// A file the person chose in Android's picker. [uri] is a content:// address, never a file path.
class PickedMedia {
  const PickedMedia({
    required this.uri,
    required this.name,
    this.sizeBytes,
    this.mimeType,
    this.durationMs,
    this.hasVideo = false,
  });

  factory PickedMedia.fromMap(Map<Object?, Object?> map) => PickedMedia(
    uri: map['uri'] as String? ?? '',
    name: map['name'] as String? ?? 'file',
    sizeBytes: (map['sizeBytes'] as num?)?.toInt(),
    mimeType: map['mimeType'] as String?,
    durationMs: (map['durationMs'] as num?)?.toInt(),
    hasVideo: map['hasVideo'] as bool? ?? false,
  );

  final String uri;
  final String name;
  final int? sizeBytes;
  final String? mimeType;
  final int? durationMs;
  final bool hasVideo;

  Duration? get duration => durationMs == null ? null : Duration(milliseconds: durationMs!);
}

/// A subtitle file chosen in the picker, already read as text.
class PickedSubtitle {
  const PickedSubtitle({required this.name, required this.text});

  final String name;
  final String text;
}

/// A notes file (PDF or text) chosen in the picker, copied into the app's cache (Notes to audio, D-37).
class PickedNotes {
  const PickedNotes({required this.name, required this.path, this.mimeType = ''});

  final String name;
  final String path;
  final String mimeType;

  bool get isPdf => mimeType == 'application/pdf' || name.toLowerCase().endsWith('.pdf');
}

/// The chosen file could not be read, or is far too big to be subtitles.
class SubtitleReadError implements Exception {
  const SubtitleReadError(this.code);

  final String code;
}

/// Dart side of FilePicker.kt.
class FilePickerChannel {
  const FilePickerChannel([this._channel = NativeChannels.picker]);

  final MethodChannel _channel;

  /// Opens the picker. Returns an empty list if the person backs out.
  Future<List<PickedMedia>> pick({bool multiple = false}) async {
    final result = await _channel.invokeListMethod<Object?>('pick', {'multiple': multiple});
    return [for (final item in result ?? const <Object?>[]) PickedMedia.fromMap(item! as Map<Object?, Object?>)];
  }

  /// Picks a .srt / .ass / .vtt file and returns its text. Null if the person backs out.
  /// Throws [SubtitleReadError] when the file can't be read.
  /// Picks a PDF or text file of notes. Null if the person backs out. Throws [SubtitleReadError] (code
  /// "unreadable" / "too_big") when the file can't be copied.
  Future<PickedNotes?> pickNotes() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('pickNotes');
      if (map == null) return null;
      return PickedNotes(
        name: map['name'] as String? ?? 'notes',
        path: map['path'] as String? ?? '',
        mimeType: map['mimeType'] as String? ?? '',
      );
    } on PlatformException catch (e) {
      throw SubtitleReadError(e.code);
    }
  }

  Future<PickedSubtitle?> pickSubtitle() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('pickSubtitle');
      if (map == null) return null;
      return PickedSubtitle(name: map['name'] as String? ?? 'subtitle', text: map['text'] as String? ?? '');
    } on PlatformException catch (e) {
      throw SubtitleReadError(e.code);
    }
  }
}
