import 'package:flutter/material.dart';

import '../../engine/video_models.dart';

/// The top-level VideoScan views (tabs). Kept separate from the broader Duration
/// view on purpose: "Short Videos" focuses on quick clips, while "Duration"
/// covers the full length spectrum — the spec asks these be clearly distinct.
enum VideoTab { all, blurry, duplicates, similar, shortVideos, duration, largeFiles }

extension VideoTabInfo on VideoTab {
  String get label => switch (this) {
        VideoTab.all => 'All Videos',
        VideoTab.blurry => 'Blurry',
        VideoTab.duplicates => 'Duplicates',
        VideoTab.similar => 'Similar',
        VideoTab.shortVideos => 'Short Videos',
        VideoTab.duration => 'Duration',
        VideoTab.largeFiles => 'Large Files',
      };

  IconData get icon => switch (this) {
        VideoTab.all => Icons.video_library_outlined,
        VideoTab.blurry => Icons.blur_on,
        VideoTab.duplicates => Icons.copy_all_outlined,
        VideoTab.similar => Icons.dynamic_feed_outlined,
        VideoTab.shortVideos => Icons.timelapse_outlined,
        VideoTab.duration => Icons.schedule_outlined,
        VideoTab.largeFiles => Icons.sd_storage_outlined,
      };

  bool get isGrouped => this == VideoTab.duplicates || this == VideoTab.similar;
}

/// Duration buckets. Short buckets power the "Short Videos" view; the longer
/// ranges power the "Duration" view. Ranges are half-open [min, max) seconds so
/// a video lands in exactly one bucket (no confusing overlap).
class DurationBucket {
  final String label;
  final double minSec;
  final double maxSec; // exclusive; double.infinity for open-ended
  const DurationBucket(this.label, this.minSec, this.maxSec);

  bool contains(double seconds) => seconds >= minSec && seconds < maxSec;
}

const List<DurationBucket> shortDurationBuckets = [
  DurationBucket('Under 5 sec', 0, 5),
  DurationBucket('5–10 sec', 5, 10),
  DurationBucket('10–30 sec', 10, 30),
  DurationBucket('30–60 sec', 30, 60),
];

const List<DurationBucket> longDurationBuckets = [
  DurationBucket('Under 5 min', 0, 300),
  DurationBucket('5–10 min', 300, 600),
  DurationBucket('10–15 min', 600, 900),
  DurationBucket('15–20 min', 900, 1200),
  DurationBucket('20–25 min', 1200, 1500),
  DurationBucket('25+ min', 1500, double.infinity),
];

/// File-size thresholds for the Large Files view (bytes). "Custom" is handled
/// separately in the UI.
class SizeThreshold {
  final String label;
  final int bytes;
  const SizeThreshold(this.label, this.bytes);
}

const int _mb = 1024 * 1024;
const List<SizeThreshold> sizeThresholds = [
  SizeThreshold('10 MB+', 10 * _mb),
  SizeThreshold('20 MB+', 20 * _mb),
  SizeThreshold('50 MB+', 50 * _mb),
  SizeThreshold('100 MB+', 100 * _mb),
  SizeThreshold('500 MB+', 500 * _mb),
  SizeThreshold('1 GB+', 1024 * _mb),
];

/// Sort keys available across views.
enum VideoSortKey { name, duration, size, date, resolution, blur }

extension VideoSortKeyInfo on VideoSortKey {
  String get label => switch (this) {
        VideoSortKey.name => 'Filename',
        VideoSortKey.duration => 'Duration',
        VideoSortKey.size => 'File size',
        VideoSortKey.date => 'Date',
        VideoSortKey.resolution => 'Resolution',
        VideoSortKey.blur => 'Blur score',
      };
}

/// Sort a copy of [videos] by [key]. [ascending] flips the order.
List<VideoItem> sortVideos(List<VideoItem> videos, VideoSortKey key, bool ascending) {
  final list = [...videos];
  int cmp(VideoItem a, VideoItem b) {
    switch (key) {
      case VideoSortKey.name:
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      case VideoSortKey.duration:
        return a.duration.compareTo(b.duration);
      case VideoSortKey.size:
        return a.sizeBytes.compareTo(b.sizeBytes);
      case VideoSortKey.date:
        return a.modified.compareTo(b.modified);
      case VideoSortKey.resolution:
        return (a.width * a.height).compareTo(b.width * b.height);
      case VideoSortKey.blur:
        return a.blurScore.compareTo(b.blurScore);
    }
  }

  list.sort((a, b) {
    final c = cmp(a, b);
    return ascending ? c : -c;
  });
  return list;
}

/// Videos at or above a size threshold.
List<VideoItem> filterBySize(List<VideoItem> videos, int minBytes) =>
    videos.where((v) => v.sizeBytes >= minBytes).toList();

/// Videos whose duration falls in [bucket].
List<VideoItem> filterByBucket(List<VideoItem> videos, DurationBucket bucket) =>
    videos.where((v) => bucket.contains(v.duration)).toList();
