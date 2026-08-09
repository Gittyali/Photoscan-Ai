import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../engine/engine_models.dart';

/// Open a full-screen, navigable gallery starting at [initialIndex].
///
/// Supports Previous/Next, an in-viewer Delete, and keyboard control:
/// ← / → move, Delete or Backspace deletes the current photo, Esc closes.
/// [onDelete] performs the actual (recoverable) delete and returns true on
/// success; the gallery then drops that photo and advances automatically.
Future<void> showPhotoGallery(
  BuildContext context, {
  required List<Photo> photos,
  required int initialIndex,
  required Future<bool> Function(Photo photo) onDelete,
}) {
  if (photos.isEmpty) return Future.value();
  return showDialog(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.92),
    builder: (_) => _GalleryDialog(
      photos: photos,
      initialIndex: initialIndex.clamp(0, photos.length - 1),
      onDelete: onDelete,
    ),
  );
}

Future<void> revealInExplorer(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('explorer', ['/select,', path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', path]);
    } else {
      await Process.run('xdg-open', [File(path).parent.path]);
    }
  } catch (_) {
    // File may have moved; not worth interrupting the user.
  }
}

class _GalleryDialog extends StatefulWidget {
  final List<Photo> photos;
  final int initialIndex;
  final Future<bool> Function(Photo photo) onDelete;

  const _GalleryDialog({
    required this.photos,
    required this.initialIndex,
    required this.onDelete,
  });

  @override
  State<_GalleryDialog> createState() => _GalleryDialogState();
}

class _GalleryDialogState extends State<_GalleryDialog> {
  late final List<Photo> _photos = List.of(widget.photos);
  late int _index = widget.initialIndex;
  bool _busy = false;

  Photo get _current => _photos[_index];

  void _prev() {
    if (_index > 0) setState(() => _index--);
  }

  void _next() {
    if (_index < _photos.length - 1) setState(() => _index++);
  }

  Future<void> _deleteCurrent() async {
    if (_busy) return;
    final victim = _current;
    setState(() => _busy = true);
    bool ok = false;
    try {
      ok = await widget.onDelete(victim);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) {
        _photos.removeAt(_index);
        if (_photos.isEmpty) {
          Navigator.of(context).pop();
          return;
        }
        if (_index >= _photos.length) _index = _photos.length - 1;
      }
    });
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't delete that photo.")),
      );
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.space) {
      _next();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _prev();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
      _deleteCurrent();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final photo = _current;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: Column(
          children: [
            // Top bar: counter + close.
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Text('${_index + 1} of ${_photos.length}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Close (Esc)',
                  ),
                ],
              ),
            ),
            // Image with prev/next side controls.
            Expanded(
              child: Row(
                children: [
                  _NavArrow(
                    icon: Icons.chevron_left,
                    tooltip: 'Previous (←)',
                    enabled: _index > 0,
                    onTap: _prev,
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: InteractiveViewer(
                        maxScale: 6,
                        child: Center(
                          child: Image.file(
                            File(photo.path),
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) => const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white54,
                                size: 64),
                          ),
                        ),
                      ),
                    ),
                  ),
                  _NavArrow(
                    icon: Icons.chevron_right,
                    tooltip: 'Next (→)',
                    enabled: _index < _photos.length - 1,
                    onTap: _next,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Bottom bar: info + actions.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      photo.name,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${photo.resolutionLabel}  •  ${Formatters.bytes(photo.sizeBytes)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: () => revealInExplorer(photo.path),
                    icon: const Icon(Icons.folder_open, color: Colors.white, size: 18),
                    tooltip: 'Show in folder',
                  ),
                  FilledButton.icon(
                    onPressed: _busy ? null : _deleteCurrent,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Delete (Del)'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavArrow extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _NavArrow({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Opacity(
        opacity: enabled ? 1 : 0.25,
        child: Tooltip(
          message: tooltip,
          child: Material(
            color: Colors.white.withValues(alpha: 0.12),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Icon(icon, color: Colors.white, size: 32),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
