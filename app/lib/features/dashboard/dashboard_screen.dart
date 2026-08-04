import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../blurry/blurry_screen.dart';
import '../common/delete_actions.dart';
import '../duplicates/duplicates_screen.dart';
import '../recovery/recovery_screen.dart';
import '../settings/settings_screen.dart';
import '../similar/similar_screen.dart';

/// Post-scan overview. Simple headline stats plus one-tap review actions.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  void _newScan(BuildContext context, WidgetRef ref) {
    resetToHome(ref);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final result = ref.watch(scanControllerProvider.select((s) => s.result));

    if (result == null) {
      // Safety net — shouldn't happen via normal navigation.
      return Center(
        child: FilledButton(
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          child: const Text('Back to start'),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                title: 'Your library at a glance',
                subtitle: result.root,
                trailing: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const RecoveryScreen()),
                      ),
                      icon: const Icon(Icons.restore_from_trash_outlined, size: 18),
                      label: const Text('Recovery Bin'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SettingsScreen()),
                      ),
                      icon: const Icon(Icons.tune, size: 18),
                      label: const Text('Settings'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: () => _newScan(context, ref),
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('New Scan'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              _StorageHero(result: result),
              const SizedBox(height: 20),

              // Responsive stat grid.
              LayoutBuilder(builder: (context, constraints) {
                final int columns = constraints.maxWidth > 860
                    ? 4
                    : constraints.maxWidth > 560
                        ? 2
                        : 1;
                final tiles = [
                  StatTile(
                    icon: Icons.photo_library_outlined,
                    accent: AppColors.accent,
                    value: Formatters.count(result.totalPhotos),
                    label: 'Total Photos',
                  ),
                  StatTile(
                    icon: Icons.copy_all_outlined,
                    accent: const Color(0xFF8B5CF6),
                    value: Formatters.count(result.duplicateCount),
                    label: 'Duplicate Copies',
                  ),
                  StatTile(
                    icon: Icons.blur_on,
                    accent: AppColors.warning,
                    value: Formatters.count(result.blurryCount),
                    label: 'Blurry Photos',
                  ),
                  StatTile(
                    icon: Icons.dynamic_feed_outlined,
                    accent: const Color(0xFF06B6D4),
                    value: Formatters.count(result.similarGroupCount),
                    label: 'Similar Groups',
                  ),
                ];
                return GridView.count(
                  crossAxisCount: columns,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 1.55,
                  children: tiles,
                );
              }),
              const SizedBox(height: 28),

              Text('Review & clean up', style: theme.textTheme.titleLarge),
              const SizedBox(height: 14),
              _ReviewAction(
                icon: Icons.copy_all_outlined,
                color: const Color(0xFF8B5CF6),
                title: 'Review Duplicates',
                subtitle: result.duplicateCount == 0
                    ? 'No exact duplicates found'
                    : '${Formatters.count(result.duplicateCount)} extra copies • recommended to remove ${Formatters.bytes(result.recoverableBytes)}',
                enabled: result.duplicateGroups.isNotEmpty,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const DuplicatesScreen()),
                ),
              ),
              const SizedBox(height: 12),
              _ReviewAction(
                icon: Icons.blur_on,
                color: AppColors.warning,
                title: 'Review Blurry',
                subtitle: result.blurryCount == 0
                    ? 'No blurry photos found'
                    : '${Formatters.count(result.blurryCount)} photos look blurry',
                enabled: result.blurryPhotos.isNotEmpty,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BlurryScreen()),
                ),
              ),
              const SizedBox(height: 12),
              _ReviewAction(
                icon: Icons.dynamic_feed_outlined,
                color: const Color(0xFF06B6D4),
                title: 'Review Similar',
                subtitle: result.similarGroupCount == 0
                    ? 'No look-alike groups found'
                    : '${Formatters.count(result.similarGroupCount)} groups of look-alike photos',
                enabled: result.similarGroups.isNotEmpty,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SimilarScreen()),
                ),
              ),
              if (result.errorFiles > 0) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Icon(Icons.info_outline,
                        size: 15, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Text(
                      '${Formatters.count(result.errorFiles)} files could not be read and were skipped.',
                      style: theme.textTheme.labelMedium,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StorageHero extends StatelessWidget {
  final ScanResult result;
  const _StorageHero({required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool hasRecovery = result.recoverableBytes > 0;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.accent.withValues(alpha: 0.14),
            const Color(0xFF60A5FA).withValues(alpha: 0.06),
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.accent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.savings_outlined, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasRecovery
                      ? 'You can recover ${Formatters.bytes(result.recoverableBytes)}'
                      : 'Your library looks tidy!',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  hasRecovery
                      ? 'By removing exact duplicate copies. Clearing look-alikes could free up to ${Formatters.bytes(result.recoverableBytes + result.potentialSimilarBytes)}.'
                      : 'No exact duplicates to remove right now.',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  const _ReviewAction({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: AppCard(
        onTap: enabled ? onTap : null,
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
            if (enabled)
              Icon(Icons.chevron_right, color: theme.iconTheme.color)
            else
              const Icon(Icons.check_circle_outline,
                  color: AppColors.success, size: 20),
          ],
        ),
      ),
    );
  }
}
