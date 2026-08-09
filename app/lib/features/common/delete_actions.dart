import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../engine/engine_client.dart';
import '../../state/app_providers.dart';
import '../../state/scan_controller.dart';
import '../../state/settings_controller.dart';

/// Deletes the given photos using the user's chosen delete mode, updates the
/// in-memory scan result, and shows an undoable confirmation. All destructive
/// paths funnel through here so behaviour (and the safety net) stays consistent.
Future<void> performDelete(
  BuildContext context,
  WidgetRef ref,
  List<String> paths, {
  String noun = 'photos',
}) async {
  final messenger = ScaffoldMessenger.of(context);

  // Nothing selected → tell the user instead of doing nothing silently.
  if (paths.isEmpty) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
            'Select the photos you want to remove first — or tap “Select all”.'),
      ),
    );
    return;
  }

  final mode = ref.read(settingsProvider).deleteMode;
  final destination = switch (mode) {
    DeleteMode.recycleBin => 'Recycle Bin',
    DeleteMode.recoveryBin => 'Recovery Bin',
    DeleteMode.permanent => 'permanently',
  };

  // Confirm — this also guarantees a visible reaction to the click.
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Text('Delete ${paths.length} $noun?'),
      content: Text(
        mode == DeleteMode.permanent
            ? 'These will be permanently deleted. This cannot be undone.'
            : 'These will be moved to the $destination. You can restore them '
                'anytime from the Recovery Bin.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(dialogCtx, true),
          child: Text(mode == DeleteMode.permanent
              ? 'Delete permanently'
              : 'Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  final engine = ref.read(engineProvider);

  try {
    final report = await engine.delete(paths, mode);
    ref.read(scanControllerProvider.notifier).applyDeletion(report.deleted);

    final n = report.deleted.length;
    final freed = Formatters.bytes(report.freedBytes);

    // Report the destination the engine ACTUALLY used (not just what was asked),
    // so the message is always truthful even if a fallback occurred.
    final parts = <String>[
      mode == DeleteMode.permanent
          ? 'Permanently deleted $n $noun'
          : 'Moved $n $noun to ${report.destinationLabel}',
      if (report.freedBytes > 0) 'freed $freed',
    ];
    if (report.refusedProtected.isNotEmpty) {
      parts.add('${report.refusedProtected.length} protected kept safe');
    }
    if (report.failed.isNotEmpty) {
      parts.add('${report.failed.length} could not be removed');
    }

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(parts.join(' • ')),
        duration: const Duration(seconds: 4),
        // A close (✕) button so the message can be dismissed instantly and
        // never blocks the Delete button underneath it.
        showCloseIcon: true,
        action: mode == DeleteMode.permanent
            ? null
            : SnackBarAction(
                label: 'Undo',
                textColor: AppColors.accent,
                onPressed: () => _undo(messenger, engine),
              ),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text("Couldn't delete: $e")),
    );
  }
}

Future<void> _undo(ScaffoldMessengerState messenger, EngineClient engine) async {
  try {
    await engine.undoLast();
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Restored. Run a new scan to see them in the lists again.'),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text("Couldn't undo: $e")));
  }
}

/// Fast single-photo delete for the full-screen viewer: no confirmation dialog
/// (the file goes to the Recycle Bin and stays recoverable), so the user can
/// blitz through photos deleting with the keyboard. Returns true on success.
Future<bool> quickDelete(WidgetRef ref, String path) async {
  final engine = ref.read(engineProvider);
  final mode = ref.read(settingsProvider).deleteMode;
  final report = await engine.delete([path], mode);
  ref.read(scanControllerProvider.notifier).applyDeletion(report.deleted);
  return report.deleted.isNotEmpty;
}

/// Toggle a photo's protected flag both in the engine and in the current view.
Future<void> toggleProtected(WidgetRef ref, String path, bool value) async {
  await ref.read(engineProvider).setProtected(path, value);
  ref.read(scanControllerProvider.notifier).setProtectedLocal(path, value);
}

// Keep the selected-folder provider import meaningful for callers that reset.
void resetToHome(WidgetRef ref) {
  ref.read(scanControllerProvider.notifier).reset();
  ref.read(selectedFolderProvider.notifier).state = null;
}
