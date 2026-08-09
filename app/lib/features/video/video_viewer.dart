import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../engine/video_models.dart';
import '../../state/settings_controller.dart';
import 'video_delete_actions.dart';

/// The built-in larger video viewer with a full control set and a keyboard-first
/// review workflow (Previous · Keep · Delete · Next). Deleting advances to the
/// next video automatically, so the user can blitz through a folder without
/// returning to the grid.
///
/// Keyboard: Space play/pause · ←/→ seek 10s · , / . previous/next video ·
/// Delete delete-then-next · K keep-then-next · F fullscreen · M mute ·
/// Esc exit fullscreen or close.
class VideoViewerScreen extends ConsumerStatefulWidget {
  final List<VideoItem> playlist;
  final int startIndex;

  const VideoViewerScreen({
    super.key,
    required this.playlist,
    required this.startIndex,
  });

  @override
  ConsumerState<VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends ConsumerState<VideoViewerScreen> {
  late final Player _player;
  late final VideoController _controller;
  late List<VideoItem> _playlist;
  late int _index;

  final List<StreamSubscription> _subs = [];
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = true;
  double _volume = 0.6;
  bool _muted = false;
  bool _fullscreen = false;
  bool _dragging = false;
  final FocusNode _focus = FocusNode();

  VideoItem get _current => _playlist[_index];

  @override
  void initState() {
    super.initState();
    _playlist = List.of(widget.playlist);
    _index = widget.startIndex.clamp(0, _playlist.length - 1);
    _volume = ref.read(settingsProvider).previewVolume;
    _player = Player();
    _controller = VideoController(_player);
    _subs.add(_player.stream.position.listen((p) {
      if (!_dragging && mounted) setState(() => _position = p);
    }));
    _subs.add(_player.stream.duration.listen((d) {
      if (mounted) setState(() => _duration = d);
    }));
    _subs.add(_player.stream.playing.listen((p) {
      if (mounted) setState(() => _playing = p);
    }));
    _open();
  }

  Future<void> _open() async {
    if (_current.error != null) return; // unreadable → show message, no play
    try {
      await _player.setVolume(_muted ? 0 : _volume * 100);
      await _player.open(Media(_current.path), play: true);
    } catch (_) {/* handled by the error state UI */}
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    _focus.dispose();
    if (_fullscreen) windowManager.setFullScreen(false);
    super.dispose();
  }

  // ---- navigation --------------------------------------------------------
  void _go(int newIndex) {
    if (_playlist.isEmpty) return;
    setState(() {
      _index = newIndex.clamp(0, _playlist.length - 1);
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    _open();
  }

  void _next() {
    if (_index < _playlist.length - 1) _go(_index + 1);
  }

  void _prev() {
    if (_index > 0) _go(_index - 1);
  }

  Future<void> _delete() async {
    final path = _current.path;
    final ok = await quickVideoDelete(ref, path);
    if (!ok || !mounted) return;
    setState(() {
      _playlist.removeAt(_index);
    });
    if (_playlist.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    // Index now points at the next video (or clamp to last). Open it.
    _go(_index.clamp(0, _playlist.length - 1));
  }

  void _keep() => _next();

  // ---- playback controls -------------------------------------------------
  void _togglePlay() => _player.playOrPause();
  void _seekBy(int seconds) {
    final target = _position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    _player.seek(clamped);
  }

  void _setVolume(double v) {
    setState(() {
      _volume = v.clamp(0.0, 1.0);
      _muted = false;
    });
    _player.setVolume(_volume * 100);
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player.setVolume(_muted ? 0 : _volume * 100);
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    try {
      await windowManager.setFullScreen(next);
    } catch (_) {}
  }

  Future<void> _onEscape() async {
    if (_fullscreen) {
      await _toggleFullscreen();
    } else {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  // ---- build -------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _togglePlay,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seekBy(-10),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seekBy(10),
        const SingleActivator(LogicalKeyboardKey.comma): _prev,
        const SingleActivator(LogicalKeyboardKey.period): _next,
        const SingleActivator(LogicalKeyboardKey.pageUp): _prev,
        const SingleActivator(LogicalKeyboardKey.pageDown): _next,
        const SingleActivator(LogicalKeyboardKey.delete): _delete,
        const SingleActivator(LogicalKeyboardKey.backspace): _delete,
        const SingleActivator(LogicalKeyboardKey.keyK): _keep,
        const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMute,
        const SingleActivator(LogicalKeyboardKey.escape): _onEscape,
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        child: ColoredBox(
          color: Colors.black,
          child: Column(
            children: [
              _TopBar(
                title: _current.name,
                position: '${_index + 1} of ${_playlist.length}',
                onClose: () => Navigator.of(context).maybePop(),
                onKeep: _keep,
                onDelete: _delete,
              ),
              Expanded(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_current.error != null)
                      _ErrorBody(item: _current)
                    else
                      Video(
                        controller: _controller,
                        controls: NoVideoControls,
                        fit: BoxFit.contain,
                      ),
                    // Prev / Next affordances.
                    Positioned(
                      left: 8,
                      child: _NavButton(
                        icon: Icons.chevron_left,
                        enabled: _index > 0,
                        onTap: _prev,
                      ),
                    ),
                    Positioned(
                      right: 8,
                      child: _NavButton(
                        icon: Icons.chevron_right,
                        enabled: _index < _playlist.length - 1,
                        onTap: _next,
                      ),
                    ),
                  ],
                ),
              ),
              _ControlBar(
                playing: _playing,
                position: _position,
                duration: _duration,
                volume: _muted ? 0 : _volume,
                muted: _muted,
                fullscreen: _fullscreen,
                onPlayPause: _togglePlay,
                onSeekBack: () => _seekBy(-10),
                onSeekForward: () => _seekBy(10),
                onSeek: (d) => _player.seek(d),
                onDragStart: () => setState(() => _dragging = true),
                onDragUpdate: (d) => setState(() => _position = d),
                onDragEnd: (d) {
                  setState(() => _dragging = false);
                  _player.seek(d);
                },
                onVolume: _setVolume,
                onVolumeEnd: (v) =>
                    ref.read(settingsProvider.notifier).setPreviewVolume(v),
                onMute: _toggleMute,
                onFullscreen: _toggleFullscreen,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final String position;
  final VoidCallback onClose;
  final VoidCallback onKeep;
  final VoidCallback onDelete;

  const _TopBar({
    required this.title,
    required this.position,
    required this.onClose,
    required this.onKeep,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            tooltip: 'Close (Esc)',
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                Text(position,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6), fontSize: 12)),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: onKeep,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
            ),
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Keep'),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: onDelete,
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class _ControlBar extends StatelessWidget {
  final bool playing;
  final Duration position;
  final Duration duration;
  final double volume;
  final bool muted;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final VoidCallback onSeekBack;
  final VoidCallback onSeekForward;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onDragStart;
  final ValueChanged<Duration> onDragUpdate;
  final ValueChanged<Duration> onDragEnd;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onVolumeEnd;
  final VoidCallback onMute;
  final VoidCallback onFullscreen;

  const _ControlBar({
    required this.playing,
    required this.position,
    required this.duration,
    required this.volume,
    required this.muted,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onSeekBack,
    required this.onSeekForward,
    required this.onSeek,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onVolume,
    required this.onVolumeEnd,
    required this.onMute,
    required this.onFullscreen,
  });

  @override
  Widget build(BuildContext context) {
    final double maxMs = duration.inMilliseconds.toDouble();
    final double sliderMax = maxMs <= 0 ? 1.0 : maxMs;
    final double value =
        position.inMilliseconds.toDouble().clamp(0.0, sliderMax).toDouble();
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        children: [
          // Scrubber.
          Row(
            children: [
              Text(Formatters.duration(position.inSeconds.toDouble()),
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
              Expanded(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: AppColors.accent,
                  ),
                  child: Slider(
                    min: 0,
                    max: sliderMax,
                    value: value,
                    onChangeStart: (_) => onDragStart(),
                    onChanged: (v) =>
                        onDragUpdate(Duration(milliseconds: v.round())),
                    onChangeEnd: (v) =>
                        onDragEnd(Duration(milliseconds: v.round())),
                  ),
                ),
              ),
              Text(Formatters.duration(duration.inSeconds.toDouble()),
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ],
          ),
          // Buttons.
          Row(
            children: [
              _CtlIcon(icon: Icons.replay_10, tooltip: 'Back 10s (←)', onTap: onSeekBack),
              _CtlIcon(
                icon: playing ? Icons.pause : Icons.play_arrow,
                tooltip: 'Play / Pause (Space)',
                large: true,
                onTap: onPlayPause,
              ),
              _CtlIcon(icon: Icons.forward_10, tooltip: 'Forward 10s (→)', onTap: onSeekForward),
              const SizedBox(width: 12),
              _CtlIcon(
                  icon: muted ? Icons.volume_off : Icons.volume_up,
                  tooltip: 'Mute (M)',
                  onTap: onMute),
              SizedBox(
                width: 110,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 2,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 5),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 10),
                    activeTrackColor: Colors.white,
                  ),
                  child: Slider(
                    value: volume,
                    onChanged: onVolume,
                    onChangeEnd: onVolumeEnd,
                  ),
                ),
              ),
              const Spacer(),
              _CtlIcon(
                icon: fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                tooltip: 'Fullscreen (F)',
                onTap: onFullscreen,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CtlIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool large;
  final VoidCallback? onTap;
  const _CtlIcon({
    required this.icon,
    required this.tooltip,
    this.large = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      iconSize: large ? 34 : 24,
      color: Colors.white,
      icon: Icon(icon),
    );
  }
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  const _NavButton(
      {required this.icon, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 0.9 : 0.25,
      child: Material(
        color: Colors.black.withValues(alpha: 0.35),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, color: Colors.white, size: 34),
          ),
        ),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  final VideoItem item;
  const _ErrorBody({required this.item});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.broken_image_outlined,
              color: AppColors.danger, size: 48),
          const SizedBox(height: 12),
          const Text("This video couldn't be read",
              style: TextStyle(color: Colors.white, fontSize: 16)),
          const SizedBox(height: 6),
          Text(item.error ?? '',
              style: const TextStyle(color: Colors.white54, fontSize: 13)),
          const SizedBox(height: 6),
          const Text('You can still delete it or move to the next one.',
              style: TextStyle(color: Colors.white54, fontSize: 13)),
        ],
      ),
    );
  }
}
