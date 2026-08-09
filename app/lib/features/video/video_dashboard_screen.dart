import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/video_models.dart';
import '../../state/video_providers.dart';
import '../../state/video_scan_controller.dart';
import '../recovery/recovery_screen.dart';
import '../settings/settings_screen.dart';
import 'video_filters.dart';
import 'video_grid_screen.dart';

/// Post-scan overview for videos: headline stats plus one-tap entries into each
/// review view. Mirrors the photo dashboard's structure and copy.
class VideoDashboardScreen extends ConsumerWidget {
  const VideoDashboardScreen({super.key});

  void _newScan(BuildContext context, WidgetRef ref) {
    ref.read(videoScanControllerProvider.notifier).reset();
    ref.read(videoSelectedFolderProvider.notifier).state = null;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _openTab(BuildContext context, VideoTab tab) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => VideoGridScreen(initialTab: tab)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final result =
        ref.watch(videoScanControllerProvider.select((s) => s.result));

    if (result == null) {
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
                title: 'Your videos at a glance',
                subtitle: result.root,
                trailing: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const RecoveryScreen()),
                      ),
                      icon: const Icon(Icons.restore_from_trash_outlined,
                          size: 18),
                      label: const Text('Recovery Bin'),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const SettingsScreen()),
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

              LayoutBuilder(builder: (context, constraints) {
                final int columns = constraints.maxWidth > 860
                    ? 4
                    : constraints.maxWidth > 560
                        ? 2
                        : 1;
                final tiles = [
                  StatTile(
                    icon: Icons.video_library_outlined,
                    accent: AppColors.accent,
                    value: Formatters.count(result.totalVideos),
                    label: 'Total Videos',
                  ),
                  StatTile(
                    icon: Icons.copy_all_outlined,
                    accent: const Color(0xFF8B5CF6),
                    value: Formatters.count(result.duplicateCount),
                    label: 'Duplicate Copies',
                  ),
                  StatTile(
                    icon: Icons.dynamic_feed_outlined,
                    accent: const Color(0xFF06B6D4),
                    value: Formatters.count(result.similarGroupCount),
                    label: 'Similar Groups',
                  ),
                  StatTile(
                    icon: Icons.blur_on,
                    accent: AppColors.warning,
                    value: Formatters.count(result.blurryCount),
                    label: 'Blurry Videos',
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

              Text('Browse & clean up', style: theme.textTheme.titleLarge),
              const SizedBox(height: 14),
              _Action(
                icon: VideoTab.all.icon,
                color: AppColors.accent,
                title: 'All Videos',
                subtitle:
                    '${Formatters.count(result.totalVideos)} videos • ${Formatters.bytes(result.totalBytes)}',
                enabled: result.totalVideos > 0,
                onTap: () => _openTab(context, VideoTab.all),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.duplicates.icon,
                color: const Color(0xFF8B5CF6),
                title: 'Duplicates',
                subtitle: result.duplicateCount == 0
                    ? 'No exact duplicates found'
                    : '${Formatters.count(result.duplicateCount)} extra copies • recommended to remove ${Formatters.bytes(result.recoverableBytes)}',
                enabled: result.duplicateGroups.isNotEmpty,
                onTap: () => _openTab(context, VideoTab.duplicates),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.similar.icon,
                color: const Color(0xFF06B6D4),
                title: 'Similar Videos',
                subtitle: result.similarGroupCount == 0
                    ? 'No look-alike groups found'
                    : '${Formatters.count(result.similarGroupCount)} groups • ⭐ best copy recommended in each',
                enabled: result.similarGroups.isNotEmpty,
                onTap: () => _openTab(context, VideoTab.similar),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.blurry.icon,
                color: AppColors.warning,
                title: 'Blurry',
                subtitle: result.blurryCount == 0
                    ? 'No blurry videos found'
                    : '${Formatters.count(result.blurryCount)} videos look low quality',
                enabled: result.blurryVideos.isNotEmpty,
                onTap: () => _openTab(context, VideoTab.blurry),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.shortVideos.icon,
                color: const Color(0xFF10B981),
                title: 'Short Videos',
                subtitle: 'Quickly review clips by length (under a minute)',
                enabled: result.totalVideos > 0,
                onTap: () => _openTab(context, VideoTab.shortVideos),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.duration.icon,
                color: const Color(0xFF3B82F6),
                title: 'Duration',
                subtitle: 'Browse the full length spectrum, minutes and up',
                enabled: result.totalVideos > 0,
                onTap: () => _openTab(context, VideoTab.duration),
              ),
              const SizedBox(height: 12),
              _Action(
                icon: VideoTab.largeFiles.icon,
                color: const Color(0xFFEF4444),
                title: 'Large Files',
                subtitle: 'Find the biggest videos — sorted largest first',
                enabled: result.totalVideos > 0,
                onTap: () => _openTab(context, VideoTab.largeFiles),
              ),

              if (result.errorFiles > 0) ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Icon(Icons.info_outline,
                        size: 15, color: AppColors.warning),
                    const SizedBox(width: 6),
                    Text(
                      '${Formatters.count(result.errorFiles)} videos could not be read and were skipped.',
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
  final VideoScanResult result;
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
            const Color(0xFF06B6D4).withValues(alpha: 0.14),
            AppColors.accent.withValues(alpha: 0.06),
          ],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF06B6D4).withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFF06B6D4),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.savings_outlined,
                color: Colors.white, size: 28),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasRecovery
                      ? 'You can recover ${Formatters.bytes(result.recoverableBytes)}'
                      : 'Your video library looks tidy!',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  hasRecovery
                      ? 'By removing exact duplicate copies. Reviewing similar and large videos could free even more.'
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

class _Action extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  const _Action({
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
            Icon(enabled ? Icons.chevron_right : Icons.block,
                color: theme.iconTheme.color),
          ],
        ),
      ),
    );
  }
}
