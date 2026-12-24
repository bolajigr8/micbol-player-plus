import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences singleton — overridden in `bootstrap()` before runApp (like ReadIn).
final sharedPreferencesProvider = Provider<SharedPreferences>((_) {
  throw UnimplementedError('Override sharedPreferencesProvider in ProviderScope before runApp.');
});

final storageServiceProvider = Provider<StorageService>((ref) => StorageService(ref.watch(sharedPreferencesProvider)));

/// Keys stored in SharedPreferences. No raw key strings anywhere else.
enum StorageKey {
  themeChoice('@micbol/theme_choice'),
  pureBlack('@micbol/pure_black'),

  // Library (S2)
  hideShortFiles('@micbol/hide_short_files'),
  hideVoiceNotes('@micbol/hide_voice_notes'),
  hiddenFolders('@micbol/hidden_folders'),
  musicSort('@micbol/music_sort'),
  videoSort('@micbol/video_sort'),

  // Player (S3)
  notificationAsked('@micbol/notification_asked'),
  playerSpeed('@micbol/player_speed'),
  playerBoost('@micbol/player_boost'),
  playerRepeat('@micbol/player_repeat'),
  playerShuffle('@micbol/player_shuffle'),

  // Video (S4)
  videoSwipeLevels('@micbol/video_swipe_levels'),
  videoSwipeSeek('@micbol/video_swipe_seek'),
  videoDoubleTap('@micbol/video_double_tap'),
  videoPinchZoom('@micbol/video_pinch_zoom'),
  videoAutoPip('@micbol/video_auto_pip'),
  videoSubtitleScale('@micbol/video_subtitle_scale'),

  // Editor (S7): the last save quality chosen
  editorQuality('@micbol/editor_quality'),

  // Videos tab (phone test round 1): folders opened most recently, newest first
  videoFolderVisits('@micbol/video_folder_visits'),
  // Videos tab (phone test round 3): how the folders are sorted
  videoFolderSort('@micbol/video_folder_sort'),

  // Notes to audio (D-37): the chosen voice and speed
  notesVoice('@micbol/notes_voice'),
  notesSpeed('@micbol/notes_speed'),

  // "Continue where you stopped" (phone test round 2): the last list, and the place in it
  lastSession('@micbol/last_session'),
  lastPlace('@micbol/last_place'),

  // First start (phone test round 1): the welcome screen was finished
  welcomeSeen('@micbol/welcome_seen'),

  // MICBOL Player Plus downloader (D-40): finished downloads, last yt-dlp update, the last choices
  downloadHistory('@micbol/download_history'),
  downloaderUpdatedAt('@micbol/downloader_updated_at'),
  downloadPrefs('@micbol/download_prefs');

  const StorageKey(this.key);
  final String key;
}

/// Typed access to small settings. Bigger data (library, playlists, notes) goes in the database.
class StorageService {
  StorageService(this._prefs);

  final SharedPreferences _prefs;

  String? getString(StorageKey key) => _prefs.getString(key.key);
  bool? getBool(StorageKey key) => _prefs.getBool(key.key);
  double? getDouble(StorageKey key) => _prefs.getDouble(key.key);
  int? getInt(StorageKey key) => _prefs.getInt(key.key);
  List<String>? getStringList(StorageKey key) => _prefs.getStringList(key.key);

  Future<void> setString(StorageKey key, String value) => _prefs.setString(key.key, value);
  Future<void> setBool(StorageKey key, bool value) => _prefs.setBool(key.key, value);
  Future<void> setDouble(StorageKey key, double value) => _prefs.setDouble(key.key, value);
  Future<void> setInt(StorageKey key, int value) => _prefs.setInt(key.key, value);
  Future<void> remove(StorageKey key) => _prefs.remove(key.key);
  Future<void> setStringList(StorageKey key, List<String> value) => _prefs.setStringList(key.key, value);
}
