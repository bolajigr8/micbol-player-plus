/// Central route table.
abstract final class AppRoutes {
  // Tabs (D-08) — order must match the shell branches.
  static const String home = '/home';
  static const String music = '/music';
  static const String videos = '/videos';
  static const String cut = '/cut';
  static const String playlists = '/playlists';
  static const String welcome = '/welcome';

  // Inside the tabs (the dock stays visible)
  static const String musicGroup = 'group/:type/:key'; // /music/group/folder/<key>
  static const String videoFolder = 'folder/:key'; // /videos/folder/<key>
  static const String playlist = ':id'; // /playlists/<id>

  // Full screens above the tabs
  static const String settings = '/settings';
  static const String search = '/search/:kind'; // /search/audio, /search/video
  static const String player = '/player';
  static const String video = '/video';
  static const String backgroundHelp = '/help/background';
  static const String privacy = '/privacy';
  static const String editor = '/edit'; // extra: EditorRequest
  static const String chooseFile = '/choose-file'; // extra: title; returns an EditorRequest
  static const String saveClip = '/save-clip'; // above the editor (shares its edit)
  static const String notes = '/notes'; // Notes to audio (D-37)
  static const String notesCheck = '/notes/check'; // extra: NotesDraft (none = show the audio being made)
  static const String notesGuide = '/notes/guide';
  static const String notesFolder = '/notes/folder'; // extra: NotesFolder (phone test round 4)
  static const String downloader = '/download'; // MICBOL Player Plus only (D-40); extra: shared text

  // Developer only (S1 test lab, see features/dev/lab_config.dart)
  static const String lab = '/dev/lab';

  /// A folder / album / artist of the Music tab. [key] may contain "/" — it is encoded here.
  static String musicGroupOf(String type, String key) => '$music/group/$type/${Uri.encodeComponent(_nonEmpty(key))}';

  static String videoFolderOf(String key) => '$videos/folder/${Uri.encodeComponent(_nonEmpty(key))}';

  static String searchOf(String kind) => '/search/$kind';

  static String playlistOf(int id) => '$playlists/$id';

  /// An empty key (storage root, unknown artist) would break the address, so it travels as "~".
  static String _nonEmpty(String key) => key.isEmpty ? '~' : key;

  static String decodeKey(String? raw) => raw == null || raw == '~' ? '' : raw;
}
