import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'settings_controller.dart';

/// Owns a **single** libmpv player shared by the whole video grid, so hovering
/// over cards never spins up hundreds of decoders. Only one card previews at a
/// time; hovering a new card takes over the one player.
///
/// Cursor position scrubs: [seekToFraction] jumps the preview to a point in the
/// timeline (left→start, right→end). The preview loops quietly at the
/// remembered volume until the cursor leaves.
class VideoPreviewController extends ChangeNotifier {
  Player? _player;
  VideoController? _videoController;
  String? _activePath;
  double _volume; // 0..1
  bool _muted = false;
  int _token = 0; // guards against races when hover switches quickly

  VideoPreviewController(this._volume);

  String? get activePath => _activePath;
  VideoController? get videoController => _videoController;
  double get volume => _volume;
  bool get muted => _muted;

  void _ensurePlayer() {
    _player ??= Player();
    _videoController ??= VideoController(_player!);
  }

  double get _effectiveVolume => _muted ? 0 : _volume;

  /// Begin previewing [path]. Safe to call repeatedly; a newer call supersedes
  /// an older one.
  Future<void> start(String path) async {
    final myToken = ++_token;
    _activePath = path;
    notifyListeners();
    try {
      _ensurePlayer();
      final player = _player!;
      await player.setVolume(_effectiveVolume * 100);
      await player.open(Media(path), play: true);
      await player.setPlaylistMode(PlaylistMode.loop);
      if (myToken != _token) return; // superseded while opening
    } catch (_) {
      if (myToken == _token) {
        _activePath = null;
        notifyListeners();
      }
    }
  }

  /// Seek the active preview to a fraction (0..1) of its duration.
  void seekToFraction(double fraction) {
    final player = _player;
    if (player == null || _activePath == null) return;
    final dur = player.state.duration;
    if (dur > Duration.zero) {
      final target = dur * fraction.clamp(0.0, 1.0);
      player.seek(target);
    }
  }

  /// Stop previewing [path] (ignored if a different card is now active).
  Future<void> stop(String path) async {
    if (_activePath != path) return;
    _token++;
    _activePath = null;
    notifyListeners();
    try {
      await _player?.pause();
    } catch (_) {}
  }

  void setVolume(double v) {
    _volume = v.clamp(0.0, 1.0);
    _muted = false;
    _player?.setVolume(_effectiveVolume * 100);
    notifyListeners();
  }

  void toggleMute() {
    _muted = !_muted;
    _player?.setVolume(_effectiveVolume * 100);
    notifyListeners();
  }

  void disposeAll() {
    _token++;
    _activePath = null;
    final p = _player;
    _player = null;
    _videoController = null;
    try {
      p?.dispose();
    } catch (_) {}
  }
}

/// A single shared preview controller for the app. Initialised with the
/// remembered preview volume; the volume it settles on is persisted by the card.
final videoPreviewProvider = Provider<VideoPreviewController>((ref) {
  final c = VideoPreviewController(ref.read(settingsProvider).previewVolume);
  ref.onDispose(c.disposeAll);
  return c;
});
