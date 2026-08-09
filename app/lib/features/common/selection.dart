import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Desktop-style multi-selection shared by the review screens.
///
/// Behaviour (matches Windows File Explorer):
/// * plain click — toggle a photo (this app builds selections by tapping);
/// * Ctrl/⌘ + click — toggle a single photo and move the anchor;
/// * Shift + click — select the range from the anchor to the clicked photo;
/// * Ctrl/⌘ + A — select everything.
///
/// The host screen supplies the ordered list of selectable photo paths (in the
/// order they appear on screen) so range-selection knows what "in between" means.
mixin ReviewSelectionMixin<T extends StatefulWidget> on State<T> {
  final Set<String> selected = {};
  String? _anchor;

  void handleTileTap(String path, List<String> ordered) {
    // Shift = range-select from the anchor. Plain click and Ctrl/⌘+click both
    // toggle a single photo (and move the anchor), which is what this app needs.
    final bool shift = HardwareKeyboard.instance.isShiftPressed;

    setState(() {
      if (shift && _anchor != null && ordered.contains(_anchor)) {
        final int a = ordered.indexOf(_anchor!);
        final int b = ordered.indexOf(path);
        if (b != -1) {
          final int lo = a < b ? a : b;
          final int hi = a < b ? b : a;
          for (int i = lo; i <= hi; i++) {
            selected.add(ordered[i]);
          }
        } else {
          _toggle(path);
          _anchor = path;
        }
      } else {
        // Plain click and Ctrl+click both toggle; Ctrl just re-anchors.
        _toggle(path);
        _anchor = path;
      }
    });
  }

  void _toggle(String path) {
    if (!selected.add(path)) selected.remove(path);
  }

  /// Toggle-all: select everything if not already all selected, else clear.
  void toggleSelectAll(List<String> ordered) {
    setState(() {
      final all = ordered.toSet();
      if (all.isNotEmpty && selected.containsAll(all)) {
        selected.clear();
      } else {
        selected.addAll(all);
      }
    });
  }

  /// Ctrl/⌘ + A — always select all (never deselect).
  void selectAllItems(List<String> ordered) {
    setState(() => selected.addAll(ordered));
  }

  /// Drop any selected paths that no longer exist (e.g. after a delete).
  void pruneSelection(Set<String> validPaths) {
    selected.retainWhere(validPaths.contains);
  }
}

/// Wraps a screen so Ctrl/⌘ + A triggers [onSelectAll]. Autofocuses so the
/// shortcut works as soon as the screen appears.
class SelectAllShortcuts extends StatelessWidget {
  final VoidCallback onSelectAll;
  final Widget child;

  const SelectAllShortcuts({
    super.key,
    required this.onSelectAll,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): onSelectAll,
        const SingleActivator(LogicalKeyboardKey.keyA, meta: true): onSelectAll,
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
