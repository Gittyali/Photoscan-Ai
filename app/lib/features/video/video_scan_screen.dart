import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/build_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../engine/video_models.dart';
import '../../state/video_scan_controller.dart';
import 'video_dashboard_screen.dart';

/// Live video-scan screen with phased progress. The engine streams progress; the
/// UI stays responsive because all decoding happens on the engine's threads.
class VideoScanScreen extends ConsumerWidget {
  const VideoScanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<VideoScanState>(videoScanControllerProvider, (prev, next) {
      if (next.status == VideoScanStatus.complete) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const VideoDashboardScreen()),
        );
      } else if (next.status == VideoScanStatus.cancelled ||
          next.status == VideoScanStatus.idle) {
        Navigator.of(context).popUntil((r) => r.isFirst);
      }
    });

    final state = ref.watch(videoScanControllerProvider);
    final theme = Theme.of(context);

    if (state.status == VideoScanStatus.error) {
      return _ScanError(
        message: state.error ?? 'Something went wrong.',
        onBack: () => Navigator.of(context).popUntil((r) => r.isFirst),
      );
    }

    final progress =
        state.progress ?? const VideoScanProgress(phase: 'indexing');
    final bool determinate = progress.isAnalyzing && progress.total > 0;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                            value: determinate ? progress.fraction : null,
                            strokeWidth: 8,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        Text(
                          determinate
                              ? '${(progress.fraction * 100).round()}%'
                              : '•••',
                          style: theme.textTheme.headlineMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                progress.phaseLabel,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                determinate
                    ? '${Formatters.count(progress.processed)} of ${Formatters.count(progress.total)} videos • ${Formatters.remaining(progress.remainingSeconds)}'
                    : progress.phase == 'indexing' && progress.scanned > 0
                        ? '${Formatters.count(progress.found)} videos found • ${Formatters.count(progress.scanned)} folders scanned'
                        : 'Your originals stay untouched.',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (progress.phase == 'indexing' && progress.scanned > 500) ...[
                const SizedBox(height: 8),
                Text(
                  'This looks like a very large folder tree. If your videos are '
                  'in one place, turn off "Include subfolders" for a faster scan.',
                  style: theme.textTheme.labelMedium,
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 10),
              if (determinate)
                Text(
                  progress.currentFile ?? '',
                  style: theme.textTheme.labelMedium,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              const SizedBox(height: 28),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      ref.read(videoScanControllerProvider.notifier).cancel(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: const Text('Cancel scan'),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Build ${BuildInfo.label}',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.hintColor),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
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
