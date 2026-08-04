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

/// Review exact duplicates. One copy per group is recommended to keep and left
/// unselected; every other copy is pre-selected for removal (never protected
/// ones). The user has the final say.
class DuplicatesScreen extends ConsumerStatefulWidget {
  const DuplicatesScreen({super.key});

  @override
  ConsumerState<DuplicatesScreen> createState() => _DuplicatesScreenState();
}

class _DuplicatesScreenState extends ConsumerState<DuplicatesScreen> {
  final Set<String> _selected = {};
  bool _initialized = false;

  List<DuplicateGroup> get _groups =>
      ref.read(scanControllerProvider).result?.duplicateGroups ?? [];

  void _preselect() {
    _selected.clear();
    for (final g in _groups) {
      for (final p in g.photos) {
        if (p.path != g.keepPath && !p.isProtected) _selected.add(p.path);
      }
    }
    _initialized = true;
  }

  List<Photo> get _deletable => [
        for (final g in _groups)
          for (final p in g.photos)
            if (p.path != g.keepPath && !p.isProtected) p,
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
    setState(() {
      if (value) {
        _selected.add(path);
      } else {
        _selected.remove(path);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      final deletable = _deletable.map((p) => p.path).toSet();
      if (_selected.containsAll(deletable) && deletable.isNotEmpty) {
        _selected.clear();
      } else {
        _selected.addAll(deletable);
      }
    });
  }

  Future<void> _delete() async {
    final paths = _selected.toList();
    await performDelete(context, ref, paths, noun: 'duplicates');
    setState(() => _selected.removeAll(paths));
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) _preselect();
    // Keep selection valid as groups change after deletion.
    ref.listen(scanControllerProvider.select((s) => s.result), (_, __) {
      final valid = {for (final p in _deletable) p.path};
      _selected.retainWhere(valid.contains);
    });

    final groups = _groups;
    final theme = Theme.of(context);
    final deletableCount = _deletable.length;

    return ReviewScaffold(
      title: 'Duplicates',
      subtitle: groups.isEmpty
          ? 'All clear'
          : '${Formatters.count(groups.length)} groups • recommended to remove ${Formatters.bytes(_deletableTotalBytes())}',
      selectedCount: _selected.length,
      selectedBytes: _selectedBytes,
      allSelected: deletableCount > 0 &&
          _selected.length >= deletableCount,
      onToggleSelectAll: _toggleSelectAll,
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
                            text: 'save ${Formatters.bytes(g.recoverableBytes)}',
                            color: AppColors.success,
                            icon: Icons.savings_outlined,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      PhotoGrid(
                        photos: g.photos,
                        selected: _selected,
                        keepPath: g.keepPath,
                        onToggle: _toggle,
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  int _deletableTotalBytes() =>
      _groups.fold(0, (s, g) => s + g.recoverableBytes);
}
