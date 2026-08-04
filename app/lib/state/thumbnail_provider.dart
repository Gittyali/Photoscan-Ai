import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_providers.dart';

/// Request key for a thumbnail (path + target size).
class ThumbRequest {
  final String path;
  final int size;
  const ThumbRequest(this.path, {this.size = 320});

  @override
  bool operator ==(Object other) =>
      other is ThumbRequest && other.path == path && other.size == size;

  @override
  int get hashCode => Object.hash(path, size);
}

/// Lazily produces a cached thumbnail file path for a photo, off the UI thread
/// (the engine generates and disk-caches it). `autoDispose` keeps memory bounded
/// as the user scrolls huge grids — off-screen requests are released.
final thumbnailProvider =
    FutureProvider.autoDispose.family<String?, ThumbRequest>((ref, req) async {
  // Keep a briefly-scrolled-away thumbnail warm to avoid flicker on fling,
  // then release it so memory stays bounded on huge libraries.
  final link = ref.keepAlive();
  final timer = Timer(const Duration(seconds: 20), link.close);
  ref.onDispose(timer.cancel);

  final engine = ref.read(engineProvider);
  return engine.thumbnail(req.path, size: req.size);
});
