import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/theme/app_colors.dart';
import '../../engine/video_models.dart';
import '../../state/settings_controller.dart';
import '../../state/video_preview_controller.dart';

/// A single video tile: poster + metadata, with hover-to-preview.
///
/// Hovering shows an *instant* scrub from the pre-generated filmstrip sprite
/// (cursor left→start, right→end — no decoding), and after a short dwell starts
/// a live looping preview with audio at the remembered volume, which the cursor
/// also scrubs. Only one live preview exists at a time (see
/// [VideoPreviewController]). The layout never shifts on hover.
class VideoCard extends ConsumerStatefulWidget {
  final VideoItem item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onOpen;

  const VideoCard({
    super.key,
    required this.item,
    required this.selected,
    required this.onTap,
    required this.onOpen,
  });

  @override
  ConsumerState<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends ConsumerState<VideoCard> {
  bool _hovering = false;
  double _fraction = 0;
  Timer? _dwell;

  VideoItem get item => widget.item;
  double get _tileAspect =>
      (item.width > 0 && item.height > 0) ? item.width / item.height : 16 / 9;

  void _onEnter() {
    if (item.error != null || item.filmstripPath == null) {
      setState(() => _hovering = true);
      return;
    }
    setState(() => _hovering = true);
    _dwell?.cancel();
    _dwell = Timer(const Duration(milliseconds: 320), () {
      ref.read(videoPreviewProvider).start(item.path);
    });
  }

  void _onHover(double width, double dx) {
    final f = width > 0 ? (dx / width).clamp(0.0, 1.0) : 0.0;
    if ((f - _fraction).abs() < 0.01) return;
    setState(() => _fraction = f);
    final preview = ref.read(videoPreviewProvider);
    if (preview.activePath == item.path) preview.seekToFraction(f);
  }

  void _onExit() {
    _dwell?.cancel();
    ref.read(videoPreviewProvider).stop(item.path);
    setState(() => _hovering = false);
  }

  @override
  void dispose() {
    _dwell?.cancel();
    // Release the shared preview if this card owned it.
    final preview = ref.read(videoPreviewProvider);
    if (preview.activePath == item.path) preview.stop(item.path);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Plain Provider -> ChangeNotifier: rebuild via ListenableBuilder below so
    // the card reacts when it gains/loses the single shared preview.
    final preview = ref.read(videoPreviewProvider);
    final selected = widget.selected;

    return MouseRegion(
      onEnter: (_) => _onEnter(),
      onExit: (_) => _onExit(),
      child: GestureDetector(
        onTap: widget.onTap,
        onDoubleTap: widget.onOpen,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.accent : theme.colorScheme.outline,
              width: selected ? 2 : 1,
            ),
            color: theme.colorScheme.surface,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ListenableBuilder(
                    listenable: preview,
                    builder: (context, _) => _Thumbnail(
                      item: item,
                      hovering: _hovering,
                      fraction: _fraction,
                      tileAspect: _tileAspect,
                      preview: preview,
                      onHover: _onHover,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    _MetaRow(item: item),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  final VideoItem item;
  final bool hovering;
  final double fraction;
  final double tileAspect;
  final VideoPreviewController preview;
  final void Function(double width, double dx) onHover;

  const _Thumbnail({
    required this.item,
    required this.hovering,
    required this.fraction,
    required this.tileAspect,
    required this.preview,
    required this.onHover,
  });

  @override
  Widget build(BuildContext context) {
    final bool live = preview.activePath == item.path &&
        preview.videoController != null;
    final int frameIdx = (item.frameCount > 1)
        ? (fraction * (item.frameCount - 1)).round().clamp(0, item.frameCount - 1)
        : 0;

    return LayoutBuilder(builder: (context, box) {
      return MouseRegion(
        onHover: (e) => onHover(box.maxWidth, e.localPosition.dx),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Colors.black),
            // Resting poster.
            if (item.posterPath != null && !live)
              Image.file(
                File(item.posterPath!),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _placeholder(context),
              )
            else if (!live && item.posterPath == null)
              _placeholder(context),
            // Scrub frame from the filmstrip sprite (instant, no decode).
            if (hovering && !live && item.filmstripPath != null && item.frameCount > 0)
              _SpriteFrame(
                file: File(item.filmstripPath!),
                count: item.frameCount,
                index: frameIdx,
                tileAspect: tileAspect,
              ),
            // Live looping preview once dwell fires.
            if (live)
              Video(
                controller: preview.videoController!,
                controls: NoVideoControls,
                fit: BoxFit.cover,
              ),
            // Error state.
            if (item.error != null) _errorOverlay(context),
            // Gradient for legible pills.
            const _BottomScrim(),
            // Top-left format pill.
            Positioned(
              left: 6,
              top: 6,
              child: _Pill(text: item.formatLabel),
            ),
            // Top-right badges.
            Positioned(
              right: 6,
              top: 6,
              child: Row(children: [
                if (item.blurLabel != null)
                  _Pill(text: item.blurLabel!, color: AppColors.warning),
                if (item.isProtected)
                  const Padding(
                    padding: EdgeInsets.only(left: 4),
                    child: Icon(Icons.shield, size: 16, color: Colors.white),
                  ),
              ]),
            ),
            // Bottom-right duration.
            Positioned(
              right: 6,
              bottom: 6,
              child: _Pill(text: item.durationLabel),
            ),
            // Bottom-left volume controls while previewing.
            if (hovering && item.error == null)
              Positioned(left: 6, bottom: 6, child: _VolumeControls(preview: preview)),
          ],
        ),
      );
    });
  }

  Widget _placeholder(BuildContext context) => Center(
        child: Icon(Icons.movie_outlined,
            size: 34, color: Colors.white.withValues(alpha: 0.5)),
      );

  Widget _errorOverlay(BuildContext context) => Container(
        color: Colors.black.withValues(alpha: 0.55),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined,
                color: AppColors.danger, size: 26),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text('Unreadable',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 11)),
            ),
          ],
        ),
      );
}

/// Shows a single tile of a horizontal filmstrip sprite. Only [tileAspect] is
/// needed (the video's own aspect); the sprite is scaled by height and shifted
/// so the requested tile is centered and clipped to the box.
class _SpriteFrame extends StatelessWidget {
  final File file;
  final int count;
  final int index;
  final double tileAspect;

  const _SpriteFrame({
    required this.file,
    required this.count,
    required this.index,
    required this.tileAspect,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final double h = box.maxHeight;
      final double tileW = h * tileAspect; // one tile's display width
      final double totalW = tileW * count;
      final double dx = -index * tileW + (box.maxWidth - tileW) / 2;
      return ClipRect(
        child: OverflowBox(
          minWidth: 0,
          maxWidth: double.infinity,
          alignment: Alignment.topLeft,
          child: Transform.translate(
            offset: Offset(dx, 0),
            child: Image.file(
              file,
              width: totalW,
              height: h,
              fit: BoxFit.fill, // sprite's native aspect already matches
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
        ),
      );
    });
  }
}

class _VolumeControls extends StatelessWidget {
  final VideoPreviewController preview;
  const _VolumeControls({required this.preview});

  @override
  Widget build(BuildContext context) {
    return Consumer(builder: (context, ref, _) {
      final muted = preview.muted || preview.volume == 0;
      return Container(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              iconSize: 16,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              padding: EdgeInsets.zero,
              icon: Icon(muted ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white),
              onPressed: () => preview.toggleMute(),
            ),
            SizedBox(
              width: 64,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 2,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 10),
                ),
                child: Slider(
                  value: preview.muted ? 0 : preview.volume,
                  onChanged: (v) => preview.setVolume(v),
                  onChangeEnd: (v) =>
                      ref.read(settingsProvider.notifier).setPreviewVolume(v),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _MetaRow extends StatelessWidget {
  final VideoItem item;
  const _MetaRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium;
    final parts = <String>[
      if (item.height > 0) item.resolutionQuality,
      item.sizeLabel,
      item.formatLabel,
      if (item.fpsLabel.isNotEmpty) item.fpsLabel,
    ];
    return Text(
      parts.join('  •  '),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color? color;
  const _Pill({required this.text, this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: (color ?? Colors.black).withValues(alpha: color != null ? 0.9 : 0.6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _BottomScrim extends StatelessWidget {
  const _BottomScrim();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.28),
            ],
            stops: const [0.65, 1.0],
          ),
        ),
      ),
    );
  }
}
