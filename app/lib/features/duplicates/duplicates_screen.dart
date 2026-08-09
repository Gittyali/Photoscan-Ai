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

/// Review exact duplicates. One copy per group is recommended to keep and left
/// unselected; every other copy is pre-selected for removal (never protected
/// ones). The user has the final say.
class DuplicatesScreen extends ConsumerStatefulWidget {
  const DuplicatesScreen({super.key});

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen>
    with ReviewSelectionMixin {
  bool _initialized = false;

  List<DuplicateGroup> get _groups =>
      ref.read(scanControllerProvider).result?.duplicateGroups ?? [];

  /// Every photo in display order (for the gallery viewer).
  List<Photo> get _orderedPhotos =>
      [for (final g in _groups) ...g.photos];

  /// Non-protected photos in display order (tap targets for range selection).
  List<String> get _selectablePaths =>
      [for (final g in _groups) for (final p in g.photos) if (!p.isProtected) p.path];

  /// The extras we recommend removing (non-keeper, non-protected).
  List<Photo> get _deletable => [
        for (final g in _groups)
          for (final p in g.photos)
            if (p.path != g.keepPath && !p.isProtected) p,
      ];

  List<String> get _deletablePaths => [for (final p in _deletable) p.path];

  void _preselect() {
    selected
      ..clear()
      ..addAll(_deletablePaths);
    _initialized = true;
  }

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
    await performDelete(context, ref, paths, noun: 'duplicates');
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
    if (!_initialized) _preselect();
    ref.listen(scanControllerProvider.select((s) => s.result), (_, __) {
      pruneSelection({for (final p in _orderedPhotos) p.path});
    });

    final groups = _groups;
    final theme = Theme.of(context);
    final deletableCount = _deletable.length;

    return SelectAllShortcuts(
      onSelectAll: () => selectAllItems(_deletablePaths),
      child: ReviewScaffold(
        title: 'Duplicates',
        subtitle: groups.isEmpty
            ? 'All clear'
            : '${Formatters.count(groups.length)} groups • recommended to remove ${Formatters.bytes(_deletableTotalBytes())}',
        selectedCount: selected.length,
        selectedBytes: _selectedBytes,
        allSelected:
            deletableCount > 0 && selected.length >= deletableCount,
        onToggleSelectAll: () => toggleSelectAll(_deletablePaths),
        onDelete: _delete,
        deleteNoun: 'duplicates',
        content: groups.isEmpty
            ? const EmptyState(
                icon: Icons.verified_outlined,
                title: 'No duplicates to review',
                message: 'Every duplicate has been handled. Nice and tidy!',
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
                            Text('${g.photos.length} identical copies',
                                style: theme.textTheme.titleMedium),
                            const SizedBox(width: 10),
                            PillBadge(
                              text:
                                  'save ${Formatters.bytes(g.recoverableBytes)}',
                              color: AppColors.success,
                              icon: Icons.savings_outlined,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        PhotoGrid(
                          photos: g.photos,
                          selected: selected,
                          keepPath: g.keepPath,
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

  int _deletableTotalBytes() =>
      _groups.fold(0, (s, g) => s + g.recoverableBytes);
}
