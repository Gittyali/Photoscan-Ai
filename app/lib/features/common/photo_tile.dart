import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/thumbnail_image.dart';
import '../../engine/engine_models.dart';
import 'delete_actions.dart';

/// A selectable photo card used across all review screens.
///
/// Single click selects (the host screen applies Ctrl/Shift modifiers);
/// double-click or the magnify button opens the full-screen gallery; the shield
/// button protects/unprotects. Protected photos can never be selected.
class SelectablePhotoTile extends ConsumerWidget {
  final Photo photo;
  final bool selected;
  final bool recommendedKeep;
  final VoidCallback onTap;
  final VoidCallback onOpen;

  const SelectablePhotoTile({
    super.key,
    required this.photo,
    required this.selected,
    required this.onTap,
    required this.onOpen,
    this.recommendedKeep = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final bool protectedPhoto = photo.isProtected;
    final bool selectable = !protectedPhoto;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: selectable ? onTap : null,
      onDoubleTap: onOpen,
      child: AnimatedContainer(
        duration: AppConstants.fastAnim,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radius),
          border: Border.all(
            color: selected ? AppColors.accent : theme.colorScheme.outline,
            width: selected ? 2 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radius - 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ThumbnailImage(path: photo.path, size: 320),
                    if (selected)
                      Container(color: AppColors.accent.withValues(alpha: 0.18)),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: _CheckDot(
                        selected: selected,
                        disabled: !selectable,
                        onTap: selectable ? onTap : null,
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Row(
                        children: [
                          _MiniButton(
                            icon: Icons.zoom_in,
                            tooltip: 'Open (double-click)',
                            onTap: onOpen,
                          ),
                          const SizedBox(width: 4),
                          _MiniButton(
                            icon: protectedPhoto
                                ? Icons.shield
                                : Icons.shield_outlined,
                            tooltip: protectedPhoto
                                ? 'Protected — click to unprotect'
                                : 'Protect this photo',
                            active: protectedPhoto,
                            onTap: () =>
                                toggleProtected(ref, photo.path, !protectedPhoto),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      bottom: 6,
                      left: 6,
                      right: 6,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          if (recommendedKeep)
                            const _Tag('Recommended to keep', AppColors.success,
                                Icons.check_circle),
                          if (photo.isBlurry && !recommendedKeep)
                            const _Tag('Looks blurry', AppColors.warning),
                          if (protectedPhoto)
                            const _Tag('Protected', AppColors.accent, Icons.shield),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                color: theme.colorScheme.surface,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      photo.name,
                      style: theme.textTheme.labelLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      '${photo.resolutionLabel}  •  ${Formatters.bytes(photo.sizeBytes)}',
                      style: theme.textTheme.labelMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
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

class _CheckDot extends StatelessWidget {
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;
  const _CheckDot({
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent
              : Colors.black.withValues(alpha: 0.35),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        child: Icon(
          selected
              ? Icons.check
              : disabled
                  ? Icons.lock
                  : null,
          size: 14,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;
  const _MiniButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: active
                ? AppColors.accent
                : Colors.black.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 15, color: Colors.white),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const _Tag(this.text, this.color, [this.icon]);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: icon == null ? 8 : 6, vertical: 3),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: Colors.white),
            const SizedBox(width: 3),
          ],
          Text(text,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// A responsive, non-scrolling grid of selectable photo tiles. Meant to sit
/// inside an outer scroll view. Selection and opening are delegated to the host
/// screen (which applies keyboard modifiers and owns the gallery list).
class PhotoGrid extends StatelessWidget {
  final List<Photo> photos;
  final Set<String> selected;
  final String? keepPath;
  final void Function(String path) onTap;
  final void Function(String path) onOpen;

  const PhotoGrid({
    super.key,
    required this.photos,
    required this.selected,
    required this.onTap,
    required this.onOpen,
    this.keepPath,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisSpacing: 14,
        crossAxisSpacing: 14,
        childAspectRatio: 0.80,
      ),
      itemCount: photos.length,
      itemBuilder: (context, i) {
        final photo = photos[i];
        return SelectablePhotoTile(
          photo: photo,
          selected: selected.contains(photo.path),
          recommendedKeep: keepPath != null && photo.path == keepPath,
          onTap: () => onTap(photo.path),
          onOpen: () => onOpen(photo.path),
        );
      },
    );
  }
}
