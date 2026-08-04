import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../common/delete_actions.dart';
import '../common/photo_tile.dart';
import '../common/review_scaffold.dart';

/// Review look-alike groups (burst shots, re-compressed copies, slight edits).
/// Nothing is ever pre-selected — similar photos are only grouped and the best
/// one recommended. The user reviews each group manually.
class SimilarScreen extends ConsumerStatefulWidget {
  const SimilarScreen({super.key});

  @override
  ConsumerState<SimilarScreen> createState() => _SimilarScreenState();
}

class _SimilarScreenState extends ConsumerState<SimilarScreen> {
  final Set<String> _selected = {};

  List<SimilarGroup> get _groups =>
      ref.read(scanControllerProvider).result?.similarGroups ?? [];

  List<Photo> get _selectable => [
        for (final g in _groups)
          for (final p in g.photos)
            if (p.path != g.bestPath && !p.isProtected) p,
      ];

  int get _selectedBytes {
    int total = 0;
    for (final g in _groups) {
      for (final p in g.photos) {
        if (_selected.contains(p.path)) total += p.sizeBytes;
      }
    }
    return total;
  }

  void _toggle(String path, bool value) {
    setState(() => value ? _selected.add(path) : _selected.remove(path));
  }

  void _toggleSelectAll() {
    setState(() {
      final all = _selectable.map((p) => p.path).toSet();
      if (_selected.containsAll(all) && all.isNotEmpty) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(all);
      }
    });
  }

  Future<void> _delete() async {
    final paths = _selected.toList();
    await performDelete(context, ref, paths, noun: 'similar photos');
    setState(() => _selected.removeAll(paths));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(scanControllerProvider.select((s) => s.result), (_, __) {
      final valid = {
        for (final g in _groups)
          for (final p in g.photos) p.path
      };
      _selected.retainWhere(valid.contains);
    });

    final groups = _groups;
    final theme = Theme.of(context);

    return ReviewScaffold(
      title: 'Similar Photos',
      subtitle: groups.isEmpty
          ? 'All clear'
          : '${Formatters.count(groups.length)} groups of look-alikes',
      selectedCount: _selected.length,
      selectedBytes: _selectedBytes,
      allSelected:
          _selectable.isNotEmpty && _selected.length >= _selectable.length,
      onToggleSelectAll: _toggleSelectAll,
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
                            text: 'up to ${Formatters.bytes(g.recoverableBytes)}',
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
                        selected: _selected,
                        keepPath: g.bestPath,
                        onToggle: _toggle,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
