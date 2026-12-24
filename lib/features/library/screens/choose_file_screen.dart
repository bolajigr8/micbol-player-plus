import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/services/routes.dart';
import '../../editor/providers/editor_controller.dart';
import '../data/library_rules.dart';
import '../providers/library_providers.dart';
import '../widgets/library_gate.dart';
import '../widgets/library_list.dart';
import '../widgets/media_tiles.dart';

/// Opens [ChooseFileScreen]; null = the person went back.
Future<EditorRequest?> chooseFileToEdit(BuildContext context, {required String title}) =>
    GoRouter.of(context).push<EditorRequest>(AppRoutes.chooseFile, extra: title);

/// "Choose a file to cut": the phone's folders with videos and with audio, right away, plus search.
/// Files the library doesn't list can still be found with "Other files" (Android's own file window).
class ChooseFileScreen extends ConsumerStatefulWidget {
  const ChooseFileScreen({super.key, required this.title});

  final String title;

  @override
  ConsumerState<ChooseFileScreen> createState() => _ChooseFileScreenState();
}

class _ChooseFileScreenState extends ConsumerState<ChooseFileScreen> with SingleTickerProviderStateMixin {
  static const List<MediaKind> _kinds = [MediaKind.video, MediaKind.audio];

  late final TabController _tabs;
  final _search = TextEditingController();
  String _query = '';

  /// The folder that is open in each tab.
  final Map<MediaKind, String> _folder = {};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _kinds.length, vsync: this)..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _chosen(MediaEntry e) =>
      Navigator.of(context)
          .pop(EditorRequest(uri: e.uri, title: e.title, duration: e.duration, isVideo: e.kind == MediaKind.video));

  Future<void> _otherFiles() async {
    final picked = await ref.read(filePickerProvider).pick();
    if (picked.isEmpty || !mounted) return;
    final file = picked.first;
    final dot = file.name.lastIndexOf('.');
    Navigator.of(context).pop(
      EditorRequest(
        uri: file.uri,
        title: dot > 0 ? file.name.substring(0, dot) : file.name,
        duration: file.duration,
        isVideo: file.hasVideo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = _kinds[_tabs.index];
    final inside = _query.isNotEmpty || _folder[kind] != null;
    return PopScope(
      canPop: !inside, // Back: out of the search, then out of the folder, then away
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_query.isNotEmpty) {
            _search.clear();
            _query = '';
          } else {
            _folder.remove(kind);
          }
        });
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          bottom: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(text: AppStrings.tabVideos),
              Tab(text: AppStrings.tabMusic),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xs, 0),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: AppStrings.searchFileHint,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (text) => setState(() => _query = text.trim()),
                    ),
                  ),
                  TextButton(onPressed: () => unawaited(_otherFiles()), child: const Text(AppStrings.otherFiles)),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(controller: _tabs, children: [for (final k in _kinds) _tab(k)]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tab(MediaKind kind) {
    final open = _folder[kind];
    final groups = ref.watch(mediaGroupsProvider((kind, GroupType.folder)));
    final Widget child;
    if (_query.isNotEmpty) {
      final found = searchEntries(ref.watch(visibleEntriesProvider(kind)).value ?? const [], _query);
      child = found.isEmpty ? const Center(child: Text(AppStrings.searchNothing)) : _files(found);
    } else if (open != null) {
      final group = groups.value?.where((g) => g.key == open).firstOrNull;
      child = Column(
        children: [
          ListTile(
            leading: const Icon(Icons.arrow_back_rounded),
            title: Text(
              group == null || group.title.isEmpty ? AppStrings.phoneStorage : group.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: const Text(AppStrings.allFolders),
            onTap: () => setState(() => _folder.remove(kind)),
          ),
          Expanded(child: _files(group?.entries ?? const [])),
        ],
      );
    } else {
      child = LibraryListBody<MediaGroup>(
        kind: kind,
        items: kind == MediaKind.video
            ? groups.whenData((folders) => recentFirst(folders, ref.watch(videoFolderVisitsProvider)))
            : groups,
        builder: (context, folders) => ListView.builder(
          padding: listPadding(context),
          itemCount: folders.length,
          itemBuilder: (_, i) =>
              GroupTile(group: folders[i], onTap: () => setState(() => _folder[kind] = folders[i].key)),
        ),
      );
    }
    return LibraryGate(kind: kind, child: child);
  }

  Widget _files(List<MediaEntry> entries) => ListView.builder(
    padding: listPadding(context),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    itemCount: entries.length,
    itemBuilder: (_, i) {
      final e = entries[i];
      return e.kind == MediaKind.video
          ? VideoTile(entry: e, onTap: () => _chosen(e))
          : SongTile(entry: e, onTap: () => _chosen(e));
    },
  );
}
