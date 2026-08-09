import 'package:flutter_test/flutter_test.dart';
import 'package:photopilot_ai/features/video/video_selection.dart';

void main() {
  final ordered = ['a', 'b', 'c', 'd', 'e'];

  group('VideoSelection (Explorer semantics)', () {
    test('plain click selects only that item', () {
      final s = VideoSelection();
      s.handleClick('a', ordered, ctrl: false, shift: false);
      expect(s.selected, {'a'});
      s.handleClick('c', ordered, ctrl: false, shift: false);
      expect(s.selected, {'c'}); // replaces, not adds
    });

    test('ctrl+click toggles individual items', () {
      final s = VideoSelection();
      s.handleClick('a', ordered, ctrl: true, shift: false);
      s.handleClick('c', ordered, ctrl: true, shift: false);
      expect(s.selected, {'a', 'c'});
      s.handleClick('a', ordered, ctrl: true, shift: false); // toggle off
      expect(s.selected, {'c'});
    });

    test('shift+click selects a contiguous range from the anchor', () {
      final s = VideoSelection();
      s.handleClick('b', ordered, ctrl: false, shift: false); // anchor = b
      s.handleClick('d', ordered, ctrl: false, shift: true);
      expect(s.selected, {'b', 'c', 'd'});
    });

    test('ctrl+shift+click extends the selection with a range', () {
      final s = VideoSelection();
      s.handleClick('a', ordered, ctrl: false, shift: false); // anchor a
      s.handleClick('a', ordered, ctrl: true, shift: false); // toggle -> empty? no, re-add
      s.selectOnly('a');
      s.handleClick('c', ordered, ctrl: true, shift: true);
      expect(s.selected.containsAll({'a', 'b', 'c'}), isTrue);
    });

    test('selectAll / toggleSelectAll', () {
      final s = VideoSelection();
      s.selectAll(ordered);
      expect(s.selected.length, ordered.length);
      s.toggleSelectAll(ordered); // all selected -> clear
      expect(s.isEmpty, isTrue);
      s.toggleSelectAll(ordered); // none -> all
      expect(s.length, ordered.length);
    });

    test('prune drops paths that no longer exist', () {
      final s = VideoSelection();
      s.selectAll(ordered);
      s.prune({'a', 'c'});
      expect(s.selected, {'a', 'c'});
    });
  });
}
