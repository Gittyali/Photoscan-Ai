import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';

/// Common chrome for the three review screens: a back-able header and a sticky
/// footer with Select All / clear and a Delete Selected button.
class ReviewScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget content;
  final int selectedCount;
  final int selectedBytes;
  final bool allSelected;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onDelete;
  final String deleteNoun;

  const ReviewScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.content,
    required this.selectedCount,
    required this.selectedBytes,
    required this.allSelected,
    required this.onToggleSelectAll,
    required this.onDelete,
    this.deleteNoun = 'photos',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        // Header.
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.headlineSmall),
                    Text(subtitle, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onToggleSelectAll,
                icon: Icon(
                    allSelected
                        ? Icons.remove_done
                        : Icons.done_all,
                    size: 18),
                label: Text(allSelected ? 'Clear selection' : 'Select all'),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(child: content),
        // Sticky footer.
        _Footer(
          selectedCount: selectedCount,
          selectedBytes: selectedBytes,
          onDelete: onDelete,
          deleteNoun: deleteNoun,
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  final int selectedCount;
  final int selectedBytes;
  final VoidCallback onDelete;
  final String deleteNoun;

  const _Footer({
    required this.selectedCount,
    required this.selectedBytes,
    required this.onDelete,
    required this.deleteNoun,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool has = selectedCount > 0;
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.colorScheme.outline)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      child: Row(
        children: [
          Icon(
            has ? Icons.check_circle : Icons.info_outline,
            size: 18,
            color: has ? AppColors.accent : theme.iconTheme.color,
          ),
          const SizedBox(width: 8),
          Text(
            has
                ? '$selectedCount selected • ${Formatters.bytes(selectedBytes)}'
                : 'Select the photos you want to remove',
            style: theme.textTheme.bodyLarge,
          ),
          const Spacer(),
          // Always tappable: when nothing is selected the handler shows a hint
          // rather than silently doing nothing.
          FilledButton.icon(
            onPressed: onDelete,
            style: FilledButton.styleFrom(
              backgroundColor: has ? AppColors.danger : AppColors.danger.withValues(alpha: 0.55),
            ),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Delete Selected'),
          ),
        ],
      ),
    );
  }
}
