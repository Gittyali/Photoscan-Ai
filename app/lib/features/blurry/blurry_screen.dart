import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../common/delete_actions.dart';
import '../common/photo_tile.dart';
import '../common/photo_viewer.dart';
import '../common/review_scaffold.dart';
import '../common/selection.dart';

/// Review photos that look blurry. Nothing is pre-selected — the whole section
/// is the recommendation; the user chooses what (if anything) to remove.
class BlurryScreen extends ConsumerStatefulWidget {
  const BlurryScreen({super.key});

  @override
  ConsumerState<BlurryScreen> createState() => _BlurryScreenState();
}

class _BlurryScreenState extends ConsumerState<BlurryScreen>
    with ReviewSelectionMixin {
  List<Photo> get _photos =>
      ref.read(scanControllerProvider).result?.blurryPhotos ?? [];

  List<String> get _selectablePaths =>
      [for (final p in _photos) if (!p.isProtected) p.path];

  int get _selectedBytes => _photos
      .where((p) => selected.contains(p.path))
      .fold(0, (s, p) => s + p.sizeBytes);

  Future<void> _delete() async {
    final paths = selected.toList();
    await performDelete(context, ref, paths, noun: 'blurry photos');
    if (mounted) setState(() => selected.removeAll(paths));
  }

  void _openViewer(String path) {
    final photos = _photos;
    final idx = photos.indexWhere((p) => p.path == path);
    showPhotoGallery(
      context,
      photos: photos,
      initialIndex: idx < 0 ? 0 : idx,
      onDelete: (p) => quickDelete(ref, p.path),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(scanControllerProvider.select((s) => s.result), (_, __) {
      pruneSelection({for (final p in _photos) p.path});
    });

    final photos = _photos;
    final selectable = _selectablePaths;

    return SelectAllShortcuts(
      onSelectAll: () => selectAllItems(selectable),
      child: ReviewScaffold(
        title: 'Blurry Photos',
        subtitle: photos.isEmpty
            ? 'All clear'
            : '${Formatters.count(photos.length)} photos look blurry',
        selectedCount: selected.length,
        selectedBytes: _selectedBytes,
        allSelected:
            selectable.isNotEmpty && selected.length >= selectable.length,
        onToggleSelectAll: () => toggleSelectAll(selectable),
        onDelete: _delete,
        deleteNoun: 'blurry photos',
        content: photos.isEmpty
            ? const EmptyState(
                icon: Icons.center_focus_strong_outlined,
                title: 'No blurry photos',
                message: 'Everything looks sharp. Nothing to review here.',
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: PhotoGrid(
                  photos: photos,
                  selected: selected,
                  onTap: (path) => handleTileTap(path, selectable),
                  onOpen: _openViewer,
                ),
              ),
      ),
    );
  }
}
