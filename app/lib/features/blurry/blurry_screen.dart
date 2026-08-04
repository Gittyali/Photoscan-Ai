import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../common/delete_actions.dart';
import '../common/photo_tile.dart';
import '../common/review_scaffold.dart';

/// Review photos that look blurry. Nothing is pre-selected — the whole section
/// is the recommendation; the user chooses what (if anything) to remove.
class BlurryScreen extends ConsumerStatefulWidget {
  const BlurryScreen({super.key});

  @override
  ConsumerState<BlurryScreen> createState() => _BlurryScreenState();
}

class _BlurryScreenState extends ConsumerState<BlurryScreen> {
  final Set<String> _selected = {};

  List<Photo> get _photos =>
      ref.read(scanControllerProvider).result?.blurryPhotos ?? [];

  List<Photo> get _selectable =>
      _photos.where((p) => !p.isProtected).toList();

  int get _selectedBytes => _photos
      .where((p) => _selected.contains(p.path))
      .fold(0, (s, p) => s + p.sizeBytes);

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
    await performDelete(context, ref, paths, noun: 'blurry photos');
    setState(() => _selected.removeAll(paths));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(scanControllerProvider.select((s) => s.result), (_, __) {
      final valid = {for (final p in _photos) p.path};
      _selected.retainWhere(valid.contains);
    });

    final photos = _photos;
    return ReviewScaffold(
      title: 'Blurry Photos',
      subtitle: photos.isEmpty
          ? 'All clear'
          : '${Formatters.count(photos.length)} photos look blurry',
      selectedCount: _selected.length,
      selectedBytes: _selectedBytes,
      allSelected:
          _selectable.isNotEmpty && _selected.length >= _selectable.length,
      onToggleSelectAll: _toggleSelectAll,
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
                selected: _selected,
                onToggle: _toggle,
              ),
            ),
    );
  }
}
