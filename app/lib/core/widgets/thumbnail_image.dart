import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/thumbnail_provider.dart';

/// Displays a photo thumbnail generated on-demand by the engine.
///
/// Never loads a full-resolution image into memory. Shows a soft placeholder
/// while loading and a graceful "can't preview" state for unreadable files.
class ThumbnailImage extends ConsumerWidget {
  final String path;
  final int size;
  final BoxFit fit;

  const ThumbnailImage({
    super.key,
    required this.path,
    this.size = 320,
    this.fit = BoxFit.cover,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(thumbnailProvider(ThumbRequest(path, size: size)));
    final theme = Theme.of(context);

    return async.when(
      loading: () => _Placeholder(color: theme.colorScheme.surfaceContainerHighest),
      error: (_, __) => _Broken(theme: theme),
      data: (thumbPath) {
        if (thumbPath == null) return _Broken(theme: theme);
        return Image.file(
          File(thumbPath),
          fit: fit,
          cacheWidth: size,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _Broken(theme: theme),
        );
      },
    );
  }
}

class _Placeholder extends StatelessWidget {
  final Color color;
  const _Placeholder({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined,
          size: 22, color: Colors.black.withValues(alpha: 0.08)),
    );
  }
}

class _Broken extends StatelessWidget {
  final ThemeData theme;
  const _Broken({required this.theme});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: theme.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.broken_image_outlined,
          color: theme.iconTheme.color?.withValues(alpha: 0.5), size: 28),
    );
  }
}
