import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/media/player_records.dart';
import '../../../core/media/queue_item.dart';

final playlistsProvider = StreamProvider<List<PlaylistInfo>>((ref) => ref.watch(appDatabaseProvider).watchPlaylists());

/// (entry id, song) in playlist order.
final playlistItemsProvider = StreamProvider.family<List<(int, QueueItem)>, int>(
  (ref, id) => ref.watch(appDatabaseProvider).watchPlaylistItems(id),
);

final playlistNameProvider = StreamProvider.family<String?, int>(
  (ref, id) => ref.watch(appDatabaseProvider).watchPlaylistName(id),
);
