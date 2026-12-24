import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/media/queue_item.dart';
import '../../../widgets/empty_state.dart';
import '../data/library_rules.dart';
import '../providers/library_providers.dart';
import '../providers/media_opener.dart';
import '../widgets/library_list.dart';
import '../widgets/media_tiles.dart';
import '../widgets/song_actions.dart';

/// Search the music (title, artist, album, folder) or the videos. Results appear while typing.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, required this.kind});

  final MediaKind kind;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audio = widget.kind == MediaKind.audio;
    final all = ref.watch(visibleEntriesProvider(widget.kind)).value ?? const <MediaEntry>[];
    final results = _query.trim().isEmpty ? const <MediaEntry>[] : searchEntries(all, _query);
    final opener = ref.read(mediaOpenerProvider);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: audio ? AppStrings.searchMusicHint : AppStrings.searchVideosHint,
            border: InputBorder.none,
          ),
          onChanged: (text) => setState(() => _query = text),
        ),
        actions: [
          if (_query.isNotEmpty)
            IconButton(
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(() {
                _controller.clear();
                _query = '';
              }),
            ),
        ],
      ),
      body: _query.trim().isEmpty
          ? const SizedBox.shrink()
          : results.isEmpty
          ? const EmptyState(
              icon: Icons.search_off_rounded,
              title: AppStrings.searchNothing,
              message: AppStrings.searchNothingBody,
            )
          : ListView.builder(
              padding: listPadding(context),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: results.length,
              itemBuilder: (context, i) {
                final entry = results[i];
                void open() => opener.open(context, entry, queue: results);
                return audio
                    ? SongTile(
                        entry: entry,
                        onTap: open,
                        onMore: () =>
                            unawaited(showSongActions(context, [QueueItem.fromEntry(entry)], title: entry.title)),
                      )
                    : VideoTile(entry: entry, onTap: open);
              },
            ),
    );
  }
}
