import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_providers.dart';

/// Small picture of a song (album art) or video (a frame). Shows [icon] while loading or when there is none.
class MediaThumb extends ConsumerStatefulWidget {
  const MediaThumb({super.key, required this.uri, required this.icon, this.width = 48, this.height = 48});

  final String uri;
  final IconData icon;
  final double width;
  final double height;

  @override
  ConsumerState<MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends ConsumerState<MediaThumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MediaThumb old) {
    super.didUpdateWidget(old);
    if (old.uri != widget.uri) _load();
  }

  void _load() {
    final cache = ref.read(thumbnailCacheProvider);
    final uri = widget.uri;
    // Two sizes only (list pictures and the big player picture), so the cache is shared well.
    final size = widget.width > 120 ? 640 : 160;
    if (cache.has(uri, size)) {
      _bytes = cache.peek(uri, size);
      return;
    }
    _bytes = null;
    unawaited(
      cache.load(uri, size: size).then((bytes) {
        if (mounted && widget.uri == uri && bytes != null) setState(() => _bytes = bytes);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bytes = _bytes;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: bytes != null
            ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true)
            : ColoredBox(
                color: scheme.surfaceContainerHigh,
                child: Icon(widget.icon, color: scheme.secondary, size: widget.height * 0.5),
              ),
      ),
    );
  }
}
