import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';

/// Bookmarks of one file, in time order.
final bookmarksProvider = StreamProvider.family<List<Bookmark>, String>(
  (ref, uri) => ref.watch(appDatabaseProvider).watchBookmarks(uri),
);

/// Home → "Continue listening" (newest first).
final resumePointsProvider = StreamProvider<List<ResumePoint>>(
  (ref) => ref.watch(appDatabaseProvider).watchResumePoints(),
);

/// Saved places of all videos (uri → place): the thin progress bar under each video picture.
final videoPositionsProvider = StreamProvider<Map<String, Duration>>(
  (ref) => ref.watch(appDatabaseProvider).watchVideoPositions(),
);
