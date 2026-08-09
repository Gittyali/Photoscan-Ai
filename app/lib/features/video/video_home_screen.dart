import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/build_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../state/app_providers.dart';
import '../../state/settings_controller.dart';
import '../../state/video_providers.dart';
import '../../state/video_scan_controller.dart';
import '../settings/settings_screen.dart';
import 'video_scan_screen.dart';

/// VideoScan home: pick a folder, choose whether to include subfolders, scan.
/// Deliberately parallels the photo home so the two areas feel identical.
class VideoHomeScreen extends ConsumerWidget {
  const VideoHomeScreen({super.key});

  Future<void> _chooseFolder(WidgetRef ref) async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose a video folder',
    );
    if (path != null) {
      ref.read(videoSelectedFolderProvider.notifier).state = path;
    }
  }

  void _startScan(BuildContext context, WidgetRef ref) {
    final folder = ref.read(videoSelectedFolderProvider);
    if (folder == null) return;
    ref.read(videoScanControllerProvider.notifier).startScan(folder);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const VideoScanScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final folder = ref.watch(videoSelectedFolderProvider);
    final includeSubfolders =
        ref.watch(settingsProvider.select((s) => s.includeSubfolders));
    final engine = ref.read(engineProvider);
    final videoSupported = engine.videoSupported;

    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 40),
            child: Column(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF06B6D4), AppColors.accent],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF06B6D4).withValues(alpha: 0.35),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.video_library_outlined,
                      color: Colors.white, size: 36),
                ),
                const SizedBox(height: 24),
                Text('Video Scan', style: theme.textTheme.displaySmall),
                const SizedBox(height: 8),
                Text(
                  'Find duplicate, similar, blurry, short and oversized videos —\n'
                  'preview them, and free up space, all on your computer.',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: theme.textTheme.bodyMedium?.color),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 36),

                if (!videoSupported) ...[
                  _VideoUnavailableNote(),
                  const SizedBox(height: 16),
                ],

                _FolderCard(folder: folder, onChoose: () => _chooseFolder(ref)),
                const SizedBox(height: 12),

                // Include subfolders (default OFF).
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  onTap: () => ref
                      .read(settingsProvider.notifier)
                      .setIncludeSubfolders(!includeSubfolders),
                  child: Row(
                    children: [
                      Checkbox(
                        value: includeSubfolders,
                        onChanged: (v) => ref
                            .read(settingsProvider.notifier)
                            .setIncludeSubfolders(v ?? false),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Include subfolders',
                                style: theme.textTheme.titleMedium),
                            Text(
                              includeSubfolders
                                  ? 'All subfolders inside the chosen folder are scanned'
                                  : 'Only the chosen folder is scanned (recommended)',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: (folder == null || !videoSupported)
                        ? null
                        : () => _startScan(context, ref),
                    icon: const Icon(Icons.search, size: 20),
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        folder == null
                            ? 'Choose a folder to begin'
                            : 'Scan Videos',
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                    icon: const Icon(Icons.tune, size: 18),
                    label: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4),
                      child: Text('Settings'),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                const _PrivacyNote(),
                const SizedBox(height: 10),
                Text(
                  'Build ${BuildInfo.label}',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: theme.hintColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final String? folder;
  final VoidCallback onChoose;
  const _FolderCard({required this.folder, required this.onChoose});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool has = folder != null;
    return AppCard(
      onTap: onChoose,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFF06B6D4).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(has ? Icons.folder : Icons.folder_open_outlined,
                color: const Color(0xFF06B6D4)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(has ? 'Selected folder' : 'Choose Folder',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  has ? folder! : 'Pick a folder that contains your videos',
                  style: theme.textTheme.bodyMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(has ? 'Change' : 'Browse',
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: const Color(0xFF06B6D4))),
        ],
      ),
    );
  }
}

class _VideoUnavailableNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppColors.warning, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'The video engine (FFmpeg) was not found. Please reinstall the app '
              'so the bundled video tools are present — Photo Scan still works.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.lock_outline, size: 15, color: AppColors.success),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            '100% offline — your videos never leave this computer.',
            style: theme.textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}
