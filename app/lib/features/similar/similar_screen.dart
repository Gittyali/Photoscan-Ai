import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../common/delete_actions.dart';
import '../common/photo_tile.dart';
import '../common/photo_viewer.dart';
import '../common/review_scaffold.dart';
import '../common/selection.dart';

/// Review look-alike groups (burst shots, re-compressed copies, slight edits).
/// Nothing is ever pre-selected — similar photos are only grouped and the best
/// one recommended. The user reviews each group manually.
class SimilarScreen extends ConsumerStatefulWidget {
  const SimilarScreen({super.key});

  @override
  ConsumerState<SimilarScreen> createState() => _SimilarScreenState();
}

class _SimilarScreenState extends ConsumerState<SimilarScreen>
    with ReviewSelectionMixin {
  List<SimilarGroup> get _groups =>
      ref.read(scanControllerProvider).result?.similarGroups ?? [];

  List<Photo> get _orderedPhotos => [for (final g in _groups) ...g.photos];

  List<String> get _selectablePaths =>
      [for (final g in _groups) for (final p in g.photos) if (!p.isProtected) p.path];

  List<Photo> get _deletable => [
        for (final g in _groups)
          for (final p in g.photos)
            if (p.path != g.bestPath && !p.isProtected) p,
      ];

  List<String> get _deletablePaths => [for (final p in _deletable) p.path];

  int get _selectedBytes {
    int total = 0;
    for (final g in _groups) {
      for (final p in g.photos) {
        if (selected.contains(p.path)) total += p.sizeBytes;
      }
    }
    return total;
  }

  Future<void> _delete() async {
    final paths = selected.toList();
    await performDelete(context, ref, paths, noun: 'similar photos');
    if (mounted) setState(() => selected.removeAll(paths));
  }

  void _openViewer(String path) {
    final photos = _orderedPhotos;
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
      pruneSelection({for (final p in _orderedPhotos) p.path});
    });

    final groups = _groups;
    final theme = Theme.of(context);

    return SelectAllShortcuts(
      onSelectAll: () => selectAllItems(_deletablePaths),
      child: ReviewScaffold(
        title: 'Similar Photos',
        subtitle: groups.isEmpty
            ? 'All clear'
            : '${Formatters.count(groups.length)} groups of look-alikes',
        selectedCount: selected.length,
        selectedBytes: _selectedBytes,
        allSelected: _deletablePaths.isNotEmpty &&
            selected.length >= _deletablePaths.length,
        onToggleSelectAll: () => toggleSelectAll(_deletablePaths),
        onDelete: _delete,
        deleteNoun: 'similar photos',
        content: groups.isEmpty
            ? const EmptyState(
                icon: Icons.collections_bookmark_outlined,
                title: 'No look-alikes',
                message:
                    'No similar photos were grouped. Burst shots and copies show up here.',
              )
            : ListView.separated(
                padding: const EdgeInsets.all(24),
                itemCount: groups.length,
                separatorBuilder: (_, __) => const SizedBox(height: 24),
                itemBuilder: (context, i) {
                  final g = groups[i];
                  return AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('${g.photos.length} look-alike photos',
                                style: theme.textTheme.titleMedium),
                            const SizedBox(width: 10),
                            PillBadge(
                              text:
                                  'up to ${Formatters.bytes(g.recoverableBytes)}',
                              color: AppColors.warning,
                              icon: Icons.sd_storage_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'We recommend keeping the sharpest, highest-quality one.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 16),
                        PhotoGrid(
                          photos: g.photos,
                          selected: selected,
                          keepPath: g.bestPath,
                          onTap: (path) =>
                              handleTileTap(path, _selectablePaths),
                          onOpen: _openViewer,
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
