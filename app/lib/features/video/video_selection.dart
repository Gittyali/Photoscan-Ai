/// Windows-Explorer-style multi-selection for the video grid.
///
/// This is intentionally *not* the photo app's [ReviewSelectionMixin], whose
/// plain click toggles a photo (a build-by-tapping model). Video review needs
/// true Explorer semantics:
///
/// * plain click — select only the clicked item (replace the selection);
/// * Ctrl/⌘ + click — add/remove a single item, move the anchor;
/// * Shift + click — select the contiguous range from the anchor;
/// * Ctrl/⌘ + Shift + click — add the range to the current selection;
/// * Ctrl/⌘ + A — select everything currently visible;
/// * click empty space — clear.
///
/// The host passes the ordered list of visible paths so range math knows what
/// "in between" means. The class is UI-agnostic (no Flutter imports) so it can
/// be unit-tested directly.
class VideoSelection {
  final Set<String> selected = {};
  String? _anchor;

  bool get isEmpty => selected.isEmpty;
  bool get isNotEmpty => selected.isNotEmpty;
  int get length => selected.length;
  bool contains(String path) => selected.contains(path);

  void clear() {
    selected.clear();
    _anchor = null;
  }

  void selectOnly(String path) {
    selected
      ..clear()
      ..add(path);
    _anchor = path;
  }

  void selectAll(List<String> ordered) {
    selected
      ..clear()
      ..addAll(ordered);
    if (ordered.isNotEmpty) _anchor = ordered.last;
  }

  bool get allSelected => false; // computed by the host against the visible set

  /// Handle a click on [path] given the current modifier keys and the ordered
  /// list of visible paths.
  void handleClick(
    String path,
    List<String> ordered, {
    required bool ctrl,
    required bool shift,
  }) {
    if (shift && _anchor != null && ordered.contains(_anchor)) {
      final int a = ordered.indexOf(_anchor!);
      final int b = ordered.indexOf(path);
      if (b == -1) {
        selectOnly(path);
        return;
      }
      final int lo = a < b ? a : b;
      final int hi = a < b ? b : a;
      final range = ordered.sublist(lo, hi + 1);
      if (ctrl) {
        selected.addAll(range); // Ctrl+Shift extends the selection
      } else {
        selected
          ..clear()
          ..addAll(range);
      }
      // Anchor stays put for shift-range selection.
      return;
    }

    if (ctrl) {
      if (!selected.add(path)) selected.remove(path);
      _anchor = path;
      return;
    }

    selectOnly(path);
  }

  /// Toggle-all convenience for a header button: select everything if not all
  /// selected, otherwise clear.
  void toggleSelectAll(List<String> ordered) {
    final all = ordered.toSet();
    if (all.isNotEmpty && selected.containsAll(all)) {
      clear();
    } else {
      selectAll(ordered);
    }
  }

  /// Drop any selected paths that no longer exist (e.g. after a delete), and
  /// return whether the anchor is still valid.
  void prune(Set<String> validPaths) {
    selected.retainWhere(validPaths.contains);
    if (_anchor != null && !validPaths.contains(_anchor)) _anchor = null;
  }

  String? get anchor => _anchor;
}
