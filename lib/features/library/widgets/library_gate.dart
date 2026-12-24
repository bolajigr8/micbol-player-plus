import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_strings.dart';
import '../../../core/media/media_entry.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../widgets/empty_state.dart';
import '../data/media_permissions.dart';
import '../providers/library_providers.dart';
import '../providers/media_opener.dart';

/// Shows [child] only when the app may read this kind of media. Otherwise explains why it needs access (D-12),
/// asks only when the person taps "Allow access", and always offers "Open one file instead" (needs no permission).
class LibraryGate extends ConsumerStatefulWidget {
  const LibraryGate({super.key, required this.kind, required this.child});

  final MediaKind kind;
  final Widget child;

  @override
  ConsumerState<LibraryGate> createState() => _LibraryGateState();
}

class _LibraryGateState extends ConsumerState<LibraryGate> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Coming back from the phone settings: check again.
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(ref.read(libraryAccessProvider(widget.kind).notifier).recheck()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _openOneFile() async {
    try {
      final picked = await ref.read(filePickerProvider).pick();
      if (picked.isEmpty || !mounted) return;
      ref.read(mediaOpenerProvider).openPicked(context, picked.first);
    } on PlatformException {
      // The picker was already open; nothing to do.
    }
  }

  @override
  Widget build(BuildContext context) {
    final audio = widget.kind == MediaKind.audio;
    final access = ref.watch(libraryAccessProvider(widget.kind));
    final notifier = ref.read(libraryAccessProvider(widget.kind).notifier);
    final openOne = TextButton(onPressed: _openOneFile, child: const Text(AppStrings.openOneFile));

    return switch (access.value) {
      null when access.isLoading => const Center(child: CircularProgressIndicator()),
      LibraryAccess.granted || LibraryAccess.limited => widget.child,
      LibraryAccess.blocked => EmptyState(
        icon: Icons.lock_outline_rounded,
        title: AppStrings.accessOffTitle,
        message: audio ? AppStrings.musicAccessOffBody : AppStrings.videoAccessOffBody,
        actions: [
          FilledButton(
            onPressed: () => unawaited(notifier.openPhoneSettings()),
            child: const Text(AppStrings.openPhoneSettings),
          ),
          openOne,
        ],
      ),
      // needsAsk, or the check itself failed: explain and offer to ask.
      _ => EmptyState(
        icon: audio ? Icons.library_music_outlined : Icons.video_library_outlined,
        title: audio ? AppStrings.musicAccessTitle : AppStrings.videoAccessTitle,
        message: audio ? AppStrings.musicAccessBody : AppStrings.videoAccessBody,
        actions: [
          FilledButton(onPressed: () => unawaited(notifier.request()), child: const Text(AppStrings.allowAccess)),
          openOne,
        ],
      ),
    };
  }
}

/// Android 14+ "selected videos only": a slim note with "Choose more" above the list.
class LimitedAccessBanner extends ConsumerWidget {
  const LimitedAccessBanner({super.key, required this.kind});

  final MediaKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(libraryAccessProvider(kind)).value != LibraryAccess.limited) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 8),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 20, color: scheme.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(AppStrings.limitedVideos, style: TextStyle(color: scheme.onPrimaryContainer)),
            ),
            TextButton(
              onPressed: () => unawaited(ref.read(libraryAccessProvider(kind).notifier).request()),
              child: const Text(AppStrings.chooseMore),
            ),
          ],
        ),
      ),
    );
  }
}
