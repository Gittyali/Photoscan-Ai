import 'package:flutter_test/flutter_test.dart';
import 'package:photopilot_ai/engine/video_models.dart';
import 'package:photopilot_ai/features/video/video_filters.dart';

VideoItem v(String name,
        {double duration = 0,
        int size = 0,
        int height = 0,
        double modified = 0,
        double blur = 0}) =>
    VideoItem(
      path: '/$name',
      name: name,
      sizeBytes: size,
      duration: duration,
      height: height,
      width: height * 16 ~/ 9,
      modified: modified,
      blurScore: blur,
    );

void main() {
  group('duration buckets are non-overlapping', () {
    test('a 3s clip lands only in the <5s short bucket', () {
      final matches = shortDurationBuckets.where((b) => b.contains(3)).toList();
      expect(matches.length, 1);
      expect(matches.first.label, 'Under 5 sec');
    });

    test('a 42s clip lands only in the 30–60 short bucket', () {
      final matches = shortDurationBuckets.where((b) => b.contains(42)).toList();
      expect(matches.length, 1);
      expect(matches.first.label, '30–60 sec');
    });

    test('boundaries are half-open (10s -> 10–30, not 5–10)', () {
      expect(shortDurationBuckets[1].contains(10), isFalse); // 5–10 excludes 10
      expect(shortDurationBuckets[2].contains(10), isTrue); // 10–30 includes 10
    });

    test('long buckets cover minutes without overlap', () {
      final matches = longDurationBuckets.where((b) => b.contains(650)).toList();
      expect(matches.length, 1);
      expect(matches.first.label, '10–15 min');
    });
  });

  group('sortVideos', () {
    final list = [
      v('b', size: 200, duration: 10, height: 720, modified: 3, blur: 50),
      v('a', size: 100, duration: 30, height: 1080, modified: 1, blur: 10),
      v('c', size: 300, duration: 5, height: 480, modified: 2, blur: 90),
    ];

    test('size descending puts the largest first', () {
      final r = sortVideos(list, VideoSortKey.size, false);
      expect(r.map((e) => e.name).toList(), ['c', 'b', 'a']);
    });

    test('blur ascending puts the most blurry (lowest score) first', () {
      final r = sortVideos(list, VideoSortKey.blur, true);
      expect(r.first.name, 'a');
    });

    test('name ascending is alphabetical', () {
      final r = sortVideos(list, VideoSortKey.name, true);
      expect(r.map((e) => e.name).toList(), ['a', 'b', 'c']);
    });
  });

  group('filterBySize', () {
    test('keeps only videos at or above the threshold', () {
      final list = [v('a', size: 10), v('b', size: 100), v('c', size: 1000)];
      final r = filterBySize(list, 100);
      expect(r.map((e) => e.name).toList(), ['b', 'c']);
    });
  });
}
