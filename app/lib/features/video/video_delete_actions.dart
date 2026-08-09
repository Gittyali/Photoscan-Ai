import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../engine/engine_client.dart';
import '../../state/app_providers.dart';
import '../../state/settings_controller.dart';
import '../../state/video_scan_controller.dart';

/// Delete videos to the Recycle Bin (per the user's delete-mode setting) and
/// update the in-memory scan result. Single deletes skip the confirmation for a
/// fast review flow; multi-selection deletes always confirm ("Move N selected
/// videos to Recycle Bin?"). Only items the engine reports as actually deleted
/// are removed from the UI, so a locked/failed file is never shown as gone.
///
/// Returns the list of paths actually deleted (empty if cancelled/failed).
Future<List<String>> performVideoDelete(
  BuildContext context,
  WidgetRef ref,
  List<String> paths,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (paths.isEmpty) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Select the videos you want to remove first.')));
    return const [];
  }

  final mode = ref.read(settingsProvider).deleteMode;
  final destination = switch (mode) {
    DeleteMode.recycleBin => 'Recycle Bin',
    DeleteMode.recoveryBin => 'Recovery Bin',
    DeleteMode.permanent => 'permanently deleted',
  };

  // Confirm only for multi-selection (spec: single delete is immediate).
  if (paths.length > 1) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(mode == DeleteMode.permanent
            ? 'Permanently delete ${paths.length} videos?'
            : 'Move ${paths.length} selected videos to $destination?'),
        content: Text(
          mode == DeleteMode.permanent
              ? 'These will be permanently deleted. This cannot be undone.'
              : 'They will be moved to the $destination and can be restored '
                  'anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(
                mode == DeleteMode.permanent ? 'Delete permanently' : 'Move to $destination'),
          ),
        ],
      ),
    );
    if (confirmed != true) return const [];
  }

  final engine = ref.read(engineProvider);
  try {
    final report = await engine.delete(paths, mode);
    ref.read(videoScanControllerProvider.notifier).applyDeletion(report.deleted);

    final n = report.deleted.length;
    final parts = <String>[
      mode == DeleteMode.permanent
          ? 'Permanently deleted $n ${_plural(n)}'
          : 'Moved $n ${_plural(n)} to ${report.destinationLabel}',
      if (report.freedBytes > 0) 'freed ${Formatters.bytes(report.freedBytes)}',
    ];
    if (report.refusedProtected.isNotEmpty) {
      parts.add('${report.refusedProtected.length} protected kept safe');
    }
    if (report.failed.isNotEmpty) {
      parts.add('${report.failed.length} could not be removed');
    }

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(parts.join(' • ')),
        duration: const Duration(seconds: 4),
        showCloseIcon: true,
        action: mode == DeleteMode.permanent
            ? null
            : SnackBarAction(
                label: 'Undo',
                textColor: AppColors.accent,
                onPressed: () => _undo(messenger, engine),
              ),
      ));
    return report.deleted;
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text("Couldn't delete: $e")));
    return const [];
  }
}

/// Fast single-video delete with no confirmation and no snackbar noise — used by
/// the viewer's keyboard-driven review flow. Returns true on success.
Future<bool> quickVideoDelete(WidgetRef ref, String path) async {
  final engine = ref.read(engineProvider);
  final mode = ref.read(settingsProvider).deleteMode;
  final report = await engine.delete([path], mode);
  ref.read(videoScanControllerProvider.notifier).applyDeletion(report.deleted);
  return report.deleted.isNotEmpty;
}

Future<void> toggleVideoProtected(WidgetRef ref, String path, bool value) async {
  await ref.read(engineProvider).setProtected(path, value);
  ref.read(videoScanControllerProvider.notifier).setProtectedLocal(path, value);
}

String _plural(int n) => n == 1 ? 'video' : 'videos';

Future<void> _undo(ScaffoldMessengerState messenger, EngineClient engine) async {
  try {
    await engine.undoLast();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('Restored. Run a new scan to see them in the lists again.')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text("Couldn't undo: $e")));
  }
}
