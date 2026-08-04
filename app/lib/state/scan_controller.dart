import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../engine/engine_client.dart';
import '../engine/engine_models.dart';
import 'app_providers.dart';
import 'settings_controller.dart';

enum ScanStatus { idle, running, complete, error, cancelled }

class ScanState {
  final ScanStatus status;
  final ScanProgress? progress;
  final ScanResult? result;
  final String? root;
  final String? error;

  const ScanState({
    this.status = ScanStatus.idle,
    this.progress,
    this.result,
    this.root,
    this.error,
  });

  ScanState copyWith({
    ScanStatus? status,
    ScanProgress? progress,
    ScanResult? result,
    String? root,
    String? error,
  }) =>
      ScanState(
        status: status ?? this.status,
        progress: progress ?? this.progress,
        result: result ?? this.result,
        root: root ?? this.root,
        error: error,
      );
}

class ScanController extends StateNotifier<ScanState> {
  ScanController(this._ref) : super(const ScanState());

  final Ref _ref;
  StreamSubscription<ScanProgress>? _progressSub;

  EngineClient get _engine => _ref.read(engineProvider);

  Future<void> startScan(String root) async {
    if (state.status == ScanStatus.running) return;

    state = ScanState(
      status: ScanStatus.running,
      root: root,
      progress: const ScanProgress(phase: 'indexing', message: 'Finding photos…'),
    );

    _progressSub?.cancel();
    _progressSub = _engine.scanProgress.listen((progress) {
      if (state.status == ScanStatus.running) {
        state = state.copyWith(progress: progress);
      }
    });

    try {
      final options = _ref.read(settingsProvider).toScanOptions();
      final result = await _engine.scan(root, options);
      await _progressSub?.cancel();

      if (result == null) {
        state = const ScanState(status: ScanStatus.cancelled);
      } else {
        state = ScanState(status: ScanStatus.complete, result: result, root: root);
      }
    } catch (e) {
      await _progressSub?.cancel();
      state = ScanState(status: ScanStatus.error, error: e.toString(), root: root);
    }
  }

  Future<void> cancel() async {
    if (state.status != ScanStatus.running) return;
    await _engine.cancelScan();
  }

  void reset() {
    _progressSub?.cancel();
    state = const ScanState();
  }

  /// Remove deleted photos from the current result so the dashboard and review
  /// screens update instantly without a re-scan.
  void applyDeletion(List<String> deletedPaths) {
    final result = state.result;
    if (result == null || deletedPaths.isEmpty) return;
    final gone = deletedPaths.toSet();

    List<Photo> keep(List<Photo> photos) =>
        photos.where((p) => !gone.contains(p.path)).toList();

    final dupGroups = result.duplicateGroups
        .map((g) => DuplicateGroup(
              id: g.id,
              photos: keep(g.photos),
              keepPath: g.keepPath,
              recoverableBytes: keep(g.photos)
                  .where((p) => p.path != g.keepPath)
                  .fold(0, (s, p) => s + p.sizeBytes),
            ))
        .where((g) => g.photos.length > 1)
        .toList();

    final simGroups = result.similarGroups
        .map((g) => SimilarGroup(
              id: g.id,
              photos: keep(g.photos),
              bestPath: g.bestPath,
              recoverableBytes: keep(g.photos)
                  .where((p) => p.path != g.bestPath)
                  .fold(0, (s, p) => s + p.sizeBytes),
            ))
        .where((g) => g.photos.length > 1)
        .toList();

    final blurry = keep(result.blurryPhotos);

    state = state.copyWith(
      result: ScanResult(
        root: result.root,
        totalPhotos: result.totalPhotos - deletedPaths.length,
        totalBytes: result.totalBytes,
        duplicateGroups: dupGroups,
        similarGroups: simGroups,
        blurryPhotos: blurry,
        errorFiles: result.errorFiles,
      ),
    );
  }

  /// Reflect a protected-flag change everywhere in the current result.
  void setProtectedLocal(String path, bool isProtected) {
    final result = state.result;
    if (result == null) return;

    Photo map(Photo p) =>
        p.path == path ? p.copyWith(isProtected: isProtected) : p;

    state = state.copyWith(
      result: ScanResult(
        root: result.root,
        totalPhotos: result.totalPhotos,
        totalBytes: result.totalBytes,
        errorFiles: result.errorFiles,
        duplicateGroups: result.duplicateGroups
            .map((g) => DuplicateGroup(
                  id: g.id,
                  photos: g.photos.map(map).toList(),
                  keepPath: g.keepPath,
                  recoverableBytes: g.recoverableBytes,
                ))
            .toList(),
        similarGroups: result.similarGroups
            .map((g) => SimilarGroup(
                  id: g.id,
                  photos: g.photos.map(map).toList(),
                  bestPath: g.bestPath,
                  recoverableBytes: g.recoverableBytes,
                ))
            .toList(),
        blurryPhotos: result.blurryPhotos.map(map).toList(),
      ),
    );
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }
}

final scanControllerProvider =
    StateNotifierProvider<ScanController, ScanState>((ref) {
  return ScanController(ref);
});
