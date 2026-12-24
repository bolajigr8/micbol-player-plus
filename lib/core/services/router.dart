import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_strings.dart';
import '../../features/dev/lab_config.dart';
import '../../features/dev/screens/test_lab_screen.dart';
import '../../features/downloader/screens/downloader_screen.dart';
import '../../features/editor/providers/editor_controller.dart';
import '../../features/editor/screens/cut_screen.dart';
import '../../features/editor/screens/editor_screen.dart';
import '../../features/editor/screens/save_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/library/data/library_rules.dart';
import '../../features/library/screens/choose_file_screen.dart';
import '../../features/library/screens/group_screen.dart';
import '../../features/library/screens/music_screen.dart';
import '../../features/library/screens/playlist_screens.dart';
import '../../features/library/screens/search_screen.dart';
import '../../features/notes/screens/notes_check_screen.dart';
import '../../features/notes/screens/notes_folder_screen.dart';
import '../../features/notes/screens/notes_guide_screen.dart';
import '../../features/notes/screens/notes_screen.dart';
import '../../features/player/screens/now_playing_screen.dart';
import '../../features/settings/screens/background_help_screen.dart';
import '../../features/settings/screens/privacy_screen.dart';
import '../../features/settings/screens/settings_screen.dart';
import '../../features/shell/home_shell.dart';
import '../../features/video/screens/video_player_screen.dart';
import '../../features/video/screens/videos_screen.dart';
import '../../features/welcome/welcome_screen.dart';
import '../edition.dart';
import '../media/media_entry.dart';
import '../media/player_records.dart';
import 'routes.dart';

/// App router: 4 tabs that keep their place (StatefulShellRoute, like ReadIn) + full screens.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: AppRoutes.home,
    // Any unknown address (e.g. a file link from another app) goes Home instead of an error page.
    onException: (_, _, router) => router.go(AppRoutes.home),
    // First start: the welcome screen (what the app offers + Android's access questions).
    redirect: (_, state) {
      final needed = ref.read(welcomeNeededProvider);
      if (needed && state.matchedLocation != AppRoutes.welcome) return AppRoutes.welcome;
      if (!needed && state.matchedLocation == AppRoutes.welcome) return AppRoutes.home;
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => HomeShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: AppRoutes.home, builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.music,
                builder: (_, _) => const MusicScreen(),
                routes: [
                  GoRoute(
                    path: AppRoutes.musicGroup,
                    builder: (_, state) => GroupScreen(
                      kind: MediaKind.audio,
                      type: GroupType.values.asNameMap()[state.pathParameters['type']] ?? GroupType.folder,
                      groupKey: AppRoutes.decodeKey(state.pathParameters['key']),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.videos,
                builder: (_, _) => const VideosScreen(),
                routes: [
                  GoRoute(
                    path: AppRoutes.videoFolder,
                    builder: (_, state) => GroupScreen(
                      kind: MediaKind.video,
                      type: GroupType.folder,
                      groupKey: AppRoutes.decodeKey(state.pathParameters['key']),
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Phone test round 1: Playlists as its own tab (songs and videos), like other big players.
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.playlists,
                builder: (_, _) => const PlaylistsScreen(),
                routes: [
                  GoRoute(
                    path: AppRoutes.playlist,
                    builder: (_, state) =>
                        PlaylistScreen(playlistId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: AppRoutes.cut, builder: (_, _) => const CutScreen())],
          ),
        ],
      ),
      GoRoute(path: AppRoutes.welcome, builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: AppRoutes.settings, builder: (_, _) => const SettingsScreen()),
      GoRoute(path: AppRoutes.player, builder: (_, _) => const NowPlayingScreen()),
      GoRoute(path: AppRoutes.video, builder: (_, _) => const VideoPlayerScreen()),
      GoRoute(path: AppRoutes.backgroundHelp, builder: (_, _) => const BackgroundHelpScreen()),
      GoRoute(path: AppRoutes.privacy, builder: (_, _) => const PrivacyScreen()),
      GoRoute(
        path: AppRoutes.editor,
        builder: (_, state) =>
            EditorScreen(request: state.extra is EditorRequest ? state.extra! as EditorRequest : null),
      ),
      GoRoute(
        path: AppRoutes.chooseFile,
        builder: (_, state) =>
            ChooseFileScreen(title: state.extra is String ? state.extra! as String : AppStrings.chooseFileToCut),
      ),
      GoRoute(path: AppRoutes.saveClip, builder: (_, _) => const SaveScreen()),
      GoRoute(path: AppRoutes.notes, builder: (_, _) => const NotesScreen()),
      GoRoute(
        path: AppRoutes.notesCheck,
        builder: (_, state) => NotesCheckScreen(draft: state.extra is NotesDraft ? state.extra! as NotesDraft : null),
      ),
      GoRoute(path: AppRoutes.notesGuide, builder: (_, _) => const NotesGuideScreen()),
      GoRoute(
        path: AppRoutes.notesFolder,
        builder: (_, state) =>
            NotesFolderScreen(folder: state.extra is NotesFolder ? state.extra! as NotesFolder : null),
      ),
      GoRoute(
        path: AppRoutes.search,
        builder: (_, state) =>
            SearchScreen(kind: MediaKind.values.asNameMap()[state.pathParameters['kind']] ?? MediaKind.audio),
      ),
      if (kLabEnabled) GoRoute(path: AppRoutes.lab, builder: (_, _) => const TestLabScreen()),
      // D-40: only in MICBOL Player Plus (a constant: the Google Play edition has no such page at all).
      if (isPlus)
        GoRoute(
          path: AppRoutes.downloader,
          builder: (_, state) => DownloaderScreen(shared: state.extra is String ? state.extra! as String : null),
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
