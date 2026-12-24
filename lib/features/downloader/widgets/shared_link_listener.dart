import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/routes.dart';
import '../providers/downloader_controller.dart';

/// Links shared from another app (Plus only). Tests replace the stream.
final sharedLinksProvider = Provider<Stream<String>>((ref) => ref.watch(downloaderChannelProvider).sharedTexts);

/// "Share → MICBOL Player Plus" in YouTube, Facebook, TikTok …: opens the downloader with the link.
class SharedLinkListener extends ConsumerStatefulWidget {
  const SharedLinkListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SharedLinkListener> createState() => _SharedLinkListenerState();
}

class _SharedLinkListenerState extends ConsumerState<SharedLinkListener> {
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = ref.read(sharedLinksProvider).listen(_open, onError: (Object _) {});
  }

  void _open(String text) {
    if (!mounted || text.trim().isEmpty) return;
    final router = GoRouter.of(context);
    final here = router.routerDelegate.currentConfiguration.uri.path;
    if (here == AppRoutes.downloader) {
      // Already open: read the new link there.
      unawaited(ref.read(downloaderProvider.notifier).openShared(text));
    } else {
      unawaited(router.push(AppRoutes.downloader, extra: text));
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
