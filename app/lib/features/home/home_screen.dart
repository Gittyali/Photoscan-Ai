import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/ui_widgets.dart';
import '../../state/app_providers.dart';
import '../../state/scan_controller.dart';
import '../scan/scan_screen.dart';
import '../settings/settings_screen.dart';

/// The home screen — deliberately minimal: choose a folder, scan, or open
/// settings. Nothing technical is shown.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _chooseFolder(WidgetRef ref) async {
    final path = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose a photo folder',
    );
    if (path != null) {
      ref.read(selectedFolderProvider.notifier).state = path;
    }
  }

  void _startScan(BuildContext context, WidgetRef ref) {
    final folder = ref.read(selectedFolderProvider);
    if (folder == null) return;
    ref.read(scanControllerProvider.notifier).startScan(folder);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final folder = ref.watch(selectedFolderProvider);

    return SingleChildScrollView(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 40),
            child: Column(
              children: [
                // Hero identity.
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [AppColors.accent, Color(0xFF60A5FA)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.35),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.auto_awesome, color: Colors.white, size: 36),
                ),
                const SizedBox(height: 24),
                Text(AppConstants.appName, style: theme.textTheme.displaySmall),
                const SizedBox(height: 8),
                Text(
                  'Find duplicates, blurry shots and look-alikes —\nand free up space, all on your computer.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.textTheme.bodyMedium?.color,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 36),

                // Folder chooser card.
                _FolderCard(
                  folder: folder,
                  onChoose: () => _chooseFolder(ref),
                ),
                const SizedBox(height: 16),

                // Primary action.
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        folder == null ? null : () => _startScan(context, ref),
                    icon: const Icon(Icons.search, size: 20),
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        folder == null ? 'Choose a folder to begin' : 'Scan Photos',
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
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(has ? Icons.folder : Icons.folder_open_outlined,
                color: AppColors.accent),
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
                  has ? folder! : 'Pick a folder — all subfolders are included',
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
                  ?.copyWith(color: AppColors.accent)),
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
            '100% offline — your photos never leave this computer.',
            style: theme.textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}
