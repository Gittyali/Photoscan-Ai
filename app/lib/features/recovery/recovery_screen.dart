import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/app_providers.dart';

/// The application Recovery Bin: restore, restore all, permanently delete, or
/// undo the last delete. Files put in the Windows Recycle Bin are handled by
/// Windows itself and are noted as such.
class RecoveryScreen extends ConsumerStatefulWidget {
  const RecoveryScreen({super.key});

  @override
  ConsumerState<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends ConsumerState<RecoveryScreen> {
  final Set<String> _selected = {};
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      _selected.clear();
      ref.invalidate(recoveryItemsProvider);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text("Couldn't complete: $e")));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmPermanent(List<String> ids) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete permanently?'),
        content: Text(
            'This will permanently remove ${ids.length} item(s). This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => ref.read(engineProvider).permanentDelete(ids));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final itemsAsync = ref.watch(recoveryItemsProvider);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Recovery Bin', style: theme.textTheme.headlineSmall),
                    Text('Restore anything you deleted — nothing is gone for good.',
                        style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run(() => ref.read(engineProvider).undoLast()),
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('Undo last delete'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: itemsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('$e')),
            data: (items) => items.isEmpty
                ? const EmptyState(
                    icon: Icons.recycling_outlined,
                    title: 'Recovery Bin is empty',
                    message: 'Deleted photos will appear here so you can restore them.',
                  )
                : _RecoveryList(
                    items: items,
                    selected: _selected,
                    onToggle: (id, v) => setState(
                        () => v ? _selected.add(id) : _selected.remove(id)),
                  ),
          ),
        ),
        _Footer(
          hasItems: (itemsAsync.value ?? []).isNotEmpty,
          selectedCount: _selected.length,
          busy: _busy,
          onRestoreSelected: () =>
              _run(() => ref.read(engineProvider).restore(_selected.toList())),
          onRestoreAll: () =>
              _run(() => ref.read(engineProvider).restoreAll()),
          onPermanent: () => _confirmPermanent(_selected.toList()),
        ),
      ],
    );
  }
}

class _RecoveryList extends StatelessWidget {
  final List<RecoveryItem> items;
  final Set<String> selected;
  final void Function(String id, bool selected) onToggle;

  const _RecoveryList({
    required this.items,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.separated(
      padding: const EdgeInsets.all(24),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final item = items[i];
        final isSelected = selected.contains(item.id);
        return AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onTap: () => onToggle(item.id, !isSelected),
          child: Row(
            children: [
              Checkbox(
                value: isSelected,
                onChanged: (v) => onToggle(item.id, v ?? false),
              ),
              const SizedBox(width: 4),
              Icon(item.inRecycleBin ? Icons.delete_sweep_outlined : Icons.image_outlined,
                  color: theme.iconTheme.color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(item.originalPath,
                        style: theme.textTheme.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (item.inRecycleBin)
                const PillBadge(text: 'In Windows Recycle Bin', color: AppColors.warning)
              else
                Text(Formatters.bytes(item.sizeBytes),
                    style: theme.textTheme.bodyMedium),
            ],
          ),
        );
      },
    );
  }
}

class _Footer extends StatelessWidget {
  final bool hasItems;
  final int selectedCount;
  final bool busy;
  final VoidCallback onRestoreSelected;
  final VoidCallback onRestoreAll;
  final VoidCallback onPermanent;

  const _Footer({
    required this.hasItems,
    required this.selectedCount,
    required this.busy,
    required this.onRestoreSelected,
    required this.onRestoreAll,
    required this.onPermanent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!hasItems) return const SizedBox.shrink();
    final bool has = selectedCount > 0;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        children: [
          Text(
            has ? '$selectedCount selected' : 'Select items to restore or remove',
            style: theme.textTheme.bodyLarge,
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: busy || !has ? null : onPermanent,
            icon: const Icon(Icons.delete_forever_outlined, size: 18),
            label: const Text('Delete permanently'),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : onRestoreAll,
            icon: const Icon(Icons.restore, size: 18),
            label: const Text('Restore all'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: busy || !has ? null : onRestoreSelected,
            icon: const Icon(Icons.unarchive_outlined, size: 18),
            label: const Text('Restore selected'),
          ),
        ],
      ),
    );
  }
}
