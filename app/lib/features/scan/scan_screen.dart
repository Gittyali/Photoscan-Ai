import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../engine/engine_models.dart';
import '../../state/scan_controller.dart';
import '../dashboard/dashboard_screen.dart';

/// Live scan screen. The engine streams progress; the UI never freezes because
/// all heavy work happens in the engine's worker processes.
class ScanScreen extends ConsumerWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // React to terminal states.
    ref.listen<ScanState>(scanControllerProvider, (prev, next) {
      if (next.status == ScanStatus.complete) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
        );
      } else if (next.status == ScanStatus.cancelled ||
          next.status == ScanStatus.idle) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });

    final state = ref.watch(scanControllerProvider);
    final theme = Theme.of(context);

    if (state.status == ScanStatus.error) {
      return _ScanError(
        message: state.error ?? 'Something went wrong.',
        onBack: () => Navigator.of(context).popUntil((r) => r.isFirst),
      );
    }

    final progress = state.progress ??
        const ScanProgress(phase: 'indexing', message: 'Finding photos…');
    final bool indexing = progress.phase == 'indexing';
    final bool grouping = progress.phase == 'grouping';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Ring + percentage.
              SizedBox(
                height: 150,
                child: Center(
                  child: SizedBox(
                    width: 130,
                    height: 130,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 130,
                          height: 130,
                          child: CircularProgressIndicator(
                            value: (indexing || grouping)
                                ? null
                                : progress.fraction,
                            strokeWidth: 8,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              (indexing || grouping)
                                  ? '•••'
                                  : '${(progress.fraction * 100).round()}%',
                              style: theme.textTheme.headlineMedium,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                indexing
                    ? 'Finding photos…'
                    : grouping
                        ? 'Almost done — organizing results…'
                        : 'Scanning your photos',
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                indexing || grouping
                    ? 'This keeps your originals untouched.'
                    : '${Formatters.count(progress.processed)} of ${Formatters.count(progress.total)} photos • ${Formatters.remaining(progress.remainingSeconds)}',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              if (!indexing && !grouping)
                Text(
                  progress.currentFile ?? '',
                  style: theme.textTheme.labelMedium,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              const SizedBox(height: 28),

              // Live findings.
              Row(
                children: [
                  Expanded(
                    child: _LiveStat(
                      icon: Icons.copy_all_outlined,
                      color: AppColors.accent,
                      value: Formatters.count(progress.duplicatesFound),
                      label: 'Duplicates',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _LiveStat(
                      icon: Icons.blur_on,
                      color: AppColors.warning,
                      value: Formatters.count(progress.blurryFound),
                      label: 'Blurry',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _LiveStat(
                      icon: Icons.sd_storage_outlined,
                      color: AppColors.success,
                      value: Formatters.bytes(progress.recoverableBytes),
                      label: 'Recoverable',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(scanControllerProvider.notifier).cancel(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('Cancel scan'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;

  const _LiveStat({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      child: Column(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 10),
          Text(value, style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _ScanError extends StatelessWidget {
  final String message;
  final VoidCallback onBack;
  const _ScanError({required this.message, required this.onBack});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 44, color: AppColors.danger),
            const SizedBox(height: 16),
            Text("Couldn't finish the scan",
                style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(message,
                style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            FilledButton(onPressed: onBack, child: const Text('Back to start')),
          ],
        ),
      ),
    );
  }
}
