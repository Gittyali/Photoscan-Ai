import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../engine/engine_client.dart';
import '../engine/video_models.dart';
import 'app_providers.dart';
import 'settings_controller.dart';

enum VideoScanStatus { idle, running, complete, error, cancelled }

class VideoScanState {
  final VideoScanStatus status;
  final VideoScanProgress? progress;
  final VideoScanResult? result;
  final String? root;
  final String? error;

  const VideoScanState({
    this.status = VideoScanStatus.idle,
    this.progress,
    this.result,
    this.root,
    this.error,
  });

  VideoScanState copyWith({
    VideoScanStatus? status,
    VideoScanProgress? progress,
    VideoScanResult? result,
    String? root,
    String? error,
  }) =>
      VideoScanState(
        status: status ?? this.status,
        progress: progress ?? this.progress,
        result: result ?? this.result,
        root: root ?? this.root,
        error: error,
      );
}

/// Mirrors [ScanController] but for videos: a small state machine plus helpers
/// that mutate the in-memory result after a delete so the grid/dashboard update
/// instantly without a re-scan.
class VideoScanController extends StateNotifier<VideoScanState> {
  VideoScanController(this._ref) : super(const VideoScanState());

  final Ref _ref;
  StreamSubscription<VideoScanProgress>? _progressSub;

  EngineClient get _engine => _ref.read(engineProvider);

  Future<void> startScan(String root) async {
    if (state.status == VideoScanStatus.running) return;

    state = VideoScanState(
      status: VideoScanStatus.running,
      root: root,
      progress: const VideoScanProgress(phase: 'indexing'),
    );

    _progressSub?.cancel();
    _progressSub = _engine.videoScanProgress.listen((progress) {
      if (state.status == VideoScanStatus.running) {
        state = state.copyWith(progress: progress);
      }
    });

    try {
      final options = _ref.read(settingsProvider).toVideoScanOptions();
      final result = await _engine.scanVideos(root, options);
      await _progressSub?.cancel();

      if (result == null) {
        state = const VideoScanState(status: VideoScanStatus.cancelled);
      } else {
        state = VideoScanState(
            status: VideoScanStatus.complete, result: result, root: root);
      }
    } catch (e) {
      await _progressSub?.cancel();
      state = VideoScanState(
          status: VideoScanStatus.error, error: e.toString(), root: root);
    }
  }

  Future<void> cancel() async {
    if (state.status != VideoScanStatus.running) return;
    await _engine.cancelScan();
  }

  void reset() {
    _progressSub?.cancel();
    state = const VideoScanState();
  }

  /// Remove deleted videos from the current result so every view updates
  /// instantly. Groups that drop below two members are removed.
  void applyDeletion(List<String> deletedPaths) {
    final result = state.result;
    if (result == null || deletedPaths.isEmpty) return;
    final gone = deletedPaths.toSet();

    List<VideoItem> keep(List<VideoItem> vs) =>
        vs.where((v) => !gone.contains(v.path)).toList();

    VideoGroup rebuild(VideoGroup g) {
      final kept = keep(g.videos);
      return VideoGroup(
        id: g.id,
        kind: g.kind,
        videos: kept,
        keepPath: g.keepPath,
        recoverableBytes: kept
            .where((v) => v.path != g.keepPath)
            .fold(0, (s, v) => s + v.sizeBytes),
        reasons: g.reasons,
      );
    }

    final dupGroups = result.duplicateGroups
        .map(rebuild)
        .where((g) => g.videos.length > 1)
        .toList();
    final simGroups = result.similarGroups
        .map(rebuild)
        .where((g) => g.videos.length > 1)
        .toList();
    final videos = keep(result.videos);
    final blurry = keep(result.blurryVideos);
    final removedBytes = result.videos
        .where((v) => gone.contains(v.path))
        .fold(0, (s, v) => s + v.sizeBytes);

    state = state.copyWith(
      result: VideoScanResult(
        root: result.root,
        totalVideos: videos.length,
        totalBytes: (result.totalBytes - removedBytes).clamp(0, 1 << 62),
        videos: videos,
        duplicateGroups: dupGroups,
        similarGroups: simGroups,
        blurryVideos: blurry,
        errorFiles: result.errorFiles,
      ),
    );
  }

  /// Reflect a protected-flag change everywhere in the current result.
  void setProtectedLocal(String path, bool isProtected) {
    final result = state.result;
    if (result == null) return;

    VideoItem map(VideoItem v) =>
        v.path == path ? v.copyWith(isProtected: isProtected) : v;
    VideoGroup mapGroup(VideoGroup g) => VideoGroup(
          id: g.id,
          kind: g.kind,
          videos: g.videos.map(map).toList(),
          keepPath: g.keepPath,
          recoverableBytes: g.recoverableBytes,
          reasons: g.reasons,
        );

    state = state.copyWith(
      result: VideoScanResult(
        root: result.root,
        totalVideos: result.totalVideos,
        totalBytes: result.totalBytes,
        videos: result.videos.map(map).toList(),
        duplicateGroups: result.duplicateGroups.map(mapGroup).toList(),
        similarGroups: result.similarGroups.map(mapGroup).toList(),
        blurryVideos: result.blurryVideos.map(map).toList(),
        errorFiles: result.errorFiles,
      ),
    );
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }
}

final videoScanControllerProvider =
    StateNotifierProvider<VideoScanController, VideoScanState>((ref) {
  return VideoScanController(ref);
});
