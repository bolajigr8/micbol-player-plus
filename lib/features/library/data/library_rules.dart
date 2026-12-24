/// Hide rules, sorting, searching and grouping of the media list. Pure Dart — no Flutter imports.
library;

import '../../../core/media/media_entry.dart';

/// What the person chose to keep out of the lists (Settings → Library).
class HideRules {
  const HideRules({this.hideShort = true, this.hideVoiceNotes = true, this.hiddenFolders = const {}});

  /// Files shorter than this are hidden when [hideShort] is on (ringtones, sound effects, short clips).
  static const Duration shortLimit = Duration(seconds: 30);

  final bool hideShort;
  final bool hideVoiceNotes;

  /// Folder paths ("Music/Old/") hidden together with their sub-folders.
  final Set<String> hiddenFolders;

  bool hides(MediaEntry e) {
    if (hideShort && e.durationMs != null && e.durationMs! < shortLimit.inMilliseconds) return true;
    if (hideVoiceNotes && e.isVoiceNote) return true;
    for (final folder in hiddenFolders) {
      if (e.folderPath.startsWith(folder)) return true;
    }
    return false;
  }

  List<MediaEntry> apply(Iterable<MediaEntry> entries) => [
    for (final e in entries)
      if (!hides(e)) e,
  ];

  HideRules copyWith({bool? hideShort, bool? hideVoiceNotes, Set<String>? hiddenFolders}) => HideRules(
    hideShort: hideShort ?? this.hideShort,
    hideVoiceNotes: hideVoiceNotes ?? this.hideVoiceNotes,
    hiddenFolders: hiddenFolders ?? this.hiddenFolders,
  );
}

enum SortField { name, dateAdded, duration, size }

class SortOrder {
  const SortOrder(this.field, {this.descending = false});

  /// Reads "name:asc" / "dateAdded:desc". Anything unknown → [fallback].
  factory SortOrder.parse(String? text, SortOrder fallback) {
    final parts = (text ?? '').split(':');
    if (parts.length != 2) return fallback;
    final field = SortField.values.where((f) => f.name == parts[0]).firstOrNull;
    if (field == null || (parts[1] != 'asc' && parts[1] != 'desc')) return fallback;
    return SortOrder(field, descending: parts[1] == 'desc');
  }

  static const SortOrder music = SortOrder(SortField.name);
  static const SortOrder videos = SortOrder(SortField.dateAdded, descending: true);

  final SortField field;
  final bool descending;

  String encode() => '${field.name}:${descending ? 'desc' : 'asc'}';

  @override
  bool operator ==(Object other) => other is SortOrder && other.field == field && other.descending == descending;

  @override
  int get hashCode => Object.hash(field, descending);
}

/// Returns a new sorted list. Ties are broken by name so the order never jumps around.
List<MediaEntry> sortEntries(Iterable<MediaEntry> entries, SortOrder order) {
  int byName(MediaEntry a, MediaEntry b) => compareNames(a.title, b.title);
  int compare(MediaEntry a, MediaEntry b) {
    final result = switch (order.field) {
      SortField.name => byName(a, b),
      SortField.dateAdded => a.dateAddedSec.compareTo(b.dateAddedSec),
      SortField.duration => (a.durationMs ?? -1).compareTo(b.durationMs ?? -1),
      SortField.size => a.sizeBytes.compareTo(b.sizeBytes),
    };
    if (result != 0) return order.descending ? -result : result;
    return byName(a, b);
  }

  return entries.toList()..sort(compare);
}

/// Case-insensitive name order; leading "the "/"a " are not ignored (simple and predictable).
int compareNames(String a, String b) {
  final result = a.toLowerCase().compareTo(b.toLowerCase());
  return result != 0 ? result : a.compareTo(b);
}

/// Every word of [query] must appear in the title, file name, artist, album or folder (any order, any case).
List<MediaEntry> searchEntries(Iterable<MediaEntry> entries, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return entries.toList();
  return [
    for (final e in entries)
      if (_matches(e, words)) e,
  ];
}

bool _matches(MediaEntry e, List<String> words) {
  final haystack = [e.title, e.displayName, e.artist ?? '', e.album ?? '', e.folderName].join(' ').toLowerCase();
  return words.every(haystack.contains);
}

enum GroupType { folder, album, artist }

/// A folder, album or artist with its files.
class MediaGroup {
  const MediaGroup({required this.type, required this.key, required this.title, required this.entries});

  final GroupType type;

  /// Stable id used in the screen address: folder path, album id/name, or artist name.
  final String key;

  /// What the person sees. Empty for unknown album/artist and the storage root — the screen fills in a word.
  final String title;
  final List<MediaEntry> entries;

  int get totalSizeBytes => entries.fold(0, (sum, e) => sum + e.sizeBytes);

  /// Newest file first — used for the picture of the group.
  MediaEntry get newest => entries.reduce((a, b) => b.dateAddedSec > a.dateAddedSec ? b : a);
}

/// Groups [entries] (keeps their order inside each group). Groups come sorted by name; unknown ones last.
List<MediaGroup> groupEntries(Iterable<MediaEntry> entries, GroupType type) {
  final map = <String, List<MediaEntry>>{};
  final titles = <String, String>{};
  for (final e in entries) {
    final (key, title) = switch (type) {
      GroupType.folder => (e.folderPath, e.folderName),
      GroupType.album => (e.album == null ? '' : (e.albumId?.toString() ?? e.album!), e.album ?? ''),
      GroupType.artist => ((e.artist ?? '').toLowerCase(), e.artist ?? ''),
    };
    (map[key] ??= []).add(e);
    titles.putIfAbsent(key, () => title);
  }
  final groups = [
    for (final MapEntry(:key, :value) in map.entries)
      MediaGroup(type: type, key: key, title: titles[key]!, entries: value),
  ];
  groups.sort((a, b) {
    if (a.title.isEmpty != b.title.isEmpty) return a.title.isEmpty ? 1 : -1;
    final byTitle = compareNames(a.title, b.title);
    return byTitle != 0 ? byTitle : a.key.compareTo(b.key);
  });
  return groups;
}

/// Video folders watched most recently come first (newest visit first); the others keep their order.
List<MediaGroup> recentFirst(List<MediaGroup> groups, List<String> visited) {
  if (visited.isEmpty) return groups;
  final rank = {for (var i = 0; i < visited.length; i++) visited[i]: i};
  final recent = groups.where((g) => rank.containsKey(g.key)).toList()
    ..sort((a, b) => rank[a.key]!.compareTo(rank[b.key]!));
  return [...recent, ...groups.where((g) => !rank.containsKey(g.key))];
}

/// How the Videos tab lists its folders.
enum FolderSort { recent, name, newest, most }

/// [groups] come sorted by name (see [groupEntries]).
List<MediaGroup> sortFolders(List<MediaGroup> groups, FolderSort sort, List<String> visited) => switch (sort) {
  FolderSort.recent => recentFirst(groups, visited),
  FolderSort.name => groups,
  FolderSort.newest => [...groups]..sort((a, b) => b.newest.dateAddedSec.compareTo(a.newest.dateAddedSec)),
  FolderSort.most => [...groups]..sort((a, b) => b.entries.length.compareTo(a.entries.length)),
};

/// [visited] with [folder] moved to the front; at most [keep] folders remembered.
List<String> addVisit(List<String> visited, String folder, {int keep = 30}) =>
    [folder, ...visited.where((f) => f != folder)].take(keep).toList();
