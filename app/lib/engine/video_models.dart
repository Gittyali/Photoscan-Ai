import 'dart:io';

import '../core/utils/formatters.dart';

/// Dart mirrors of the VideoScan engine's data structures. Field names follow
/// the JSON the Python side emits (camelCase) exactly.

class VideoItem {
  final String path;
  final String name;
  final int sizeBytes;
  final double modified; // epoch seconds
  final double duration; // seconds
  final int width;
  final int height;
  final String container;
  final String videoCodec;
  final String audioCodec;
  final int bitrate; // bits/sec
  final double fps;
  final bool hasAudio;
  final String? posterPath;
  final String? filmstripPath;
  final int frameCount; // frames in the filmstrip sprite (for scrubbing)
  final double blurScore;
  final String blurClass; // ok | possibly_blurry | blurry | very_blurry
  final bool isProtected;
  final String? error;

  const VideoItem({
    required this.path,
    required this.name,
    required this.sizeBytes,
    this.modified = 0,
    this.duration = 0,
    this.width = 0,
    this.height = 0,
    this.container = '',
    this.videoCodec = '',
    this.audioCodec = '',
    this.bitrate = 0,
    this.fps = 0,
    this.hasAudio = false,
    this.posterPath,
    this.filmstripPath,
    this.frameCount = 0,
    this.blurScore = 0,
    this.blurClass = 'ok',
    this.isProtected = false,
    this.error,
  });

  bool get isReadable => error == null;
  String get folder => File(path).parent.path;

  /// Uppercase container/format label derived from the file extension (falls
  /// back to the ffprobe container name): "MP4", "MOV", "MKV".
  String get formatLabel {
    final dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      return name.substring(dot + 1).toUpperCase();
    }
    if (container.isNotEmpty) return container.split(',').first.toUpperCase();
    return '—';
  }

  String get durationLabel => Formatters.duration(duration);
  String get sizeLabel => Formatters.bytes(sizeBytes);
  String get resolutionQuality => Formatters.resolutionLabel(height);
  String get resolutionExact =>
      width > 0 && height > 0 ? '$width × $height' : '—';

  /// Bitrate as "5.2 Mbps" / "800 kbps" (0 = unknown → empty).
  String get bitrateLabel {
    if (bitrate <= 0) return '';
    if (bitrate >= 1000000) return '${(bitrate / 1000000).toStringAsFixed(1)} Mbps';
    return '${(bitrate / 1000).round()} kbps';
  }

  String get fpsLabel => fps > 0 ? '${fps.round()} fps' : '';

  bool get isBlurry => blurClass == 'blurry' || blurClass == 'very_blurry';

  /// Plain-language blur label for the UI, or null when not blurry.
  String? get blurLabel => switch (blurClass) {
        'very_blurry' => 'Very blurry',
        'blurry' => 'Blurry',
        'possibly_blurry' => 'Possibly blurry',
        _ => null,
      };

  VideoItem copyWith({bool? isProtected}) => VideoItem(
        path: path,
        name: name,
        sizeBytes: sizeBytes,
        modified: modified,
        duration: duration,
        width: width,
        height: height,
        container: container,
        videoCodec: videoCodec,
        audioCodec: audioCodec,
        bitrate: bitrate,
        fps: fps,
        hasAudio: hasAudio,
        posterPath: posterPath,
        filmstripPath: filmstripPath,
        frameCount: frameCount,
        blurScore: blurScore,
        blurClass: blurClass,
        isProtected: isProtected ?? this.isProtected,
        error: error,
      );

  factory VideoItem.fromJson(Map<String, dynamic> j) => VideoItem(
        path: j['path'] as String,
        name: j['name'] as String,
        sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
        modified: (j['modified'] as num?)?.toDouble() ?? 0,
        duration: (j['duration'] as num?)?.toDouble() ?? 0,
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        container: j['container'] as String? ?? '',
        videoCodec: j['videoCodec'] as String? ?? '',
        audioCodec: j['audioCodec'] as String? ?? '',
        bitrate: (j['bitrate'] as num?)?.toInt() ?? 0,
        fps: (j['fps'] as num?)?.toDouble() ?? 0,
        hasAudio: j['hasAudio'] as bool? ?? false,
        posterPath: j['posterPath'] as String?,
        filmstripPath: j['filmstripPath'] as String?,
        frameCount: (j['frameCount'] as num?)?.toInt() ?? 0,
        blurScore: (j['blurScore'] as num?)?.toDouble() ?? 0,
        blurClass: j['blurClass'] as String? ?? 'ok',
        isProtected: j['isProtected'] as bool? ?? false,
        error: j['error'] as String?,
      );
}

class VideoGroup {
  final String id;
  final String kind; // duplicate | similar
  final List<VideoItem> videos;
  final String keepPath;
  final int recoverableBytes;
  final List<String> reasons;

  const VideoGroup({
    required this.id,
    required this.kind,
    required this.videos,
    required this.keepPath,
    required this.recoverableBytes,
    this.reasons = const [],
  });

  factory VideoGroup.fromJson(Map<String, dynamic> j) => VideoGroup(
        id: j['id'] as String,
        kind: j['kind'] as String? ?? 'duplicate',
        videos: (j['videos'] as List)
            .map((e) => VideoItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        keepPath: j['keepPath'] as String,
        recoverableBytes: (j['recoverableBytes'] as num?)?.toInt() ?? 0,
        reasons: (j['reasons'] as List? ?? []).cast<String>(),
      );
}

class VideoScanResult {
  final String root;
  final int totalVideos;
  final int totalBytes;
  final List<VideoItem> videos;
  final List<VideoGroup> duplicateGroups;
  final List<VideoGroup> similarGroups;
  final List<VideoItem> blurryVideos;
  final int errorFiles;

  const VideoScanResult({
    required this.root,
    required this.totalVideos,
    required this.totalBytes,
    required this.videos,
    required this.duplicateGroups,
    required this.similarGroups,
    required this.blurryVideos,
    required this.errorFiles,
  });

  int get duplicateCount =>
      duplicateGroups.fold(0, (s, g) => s + (g.videos.length - 1).clamp(0, 1 << 30));
  int get similarGroupCount => similarGroups.length;
  int get blurryCount => blurryVideos.length;
  int get recoverableBytes =>
      duplicateGroups.fold(0, (s, g) => s + g.recoverableBytes);
  int get potentialSimilarBytes =>
      similarGroups.fold(0, (s, g) => s + g.recoverableBytes);

  factory VideoScanResult.fromJson(Map<String, dynamic> j) => VideoScanResult(
        root: j['root'] as String,
        totalVideos: (j['totalVideos'] as num?)?.toInt() ?? 0,
        totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
        errorFiles: (j['errorFiles'] as num?)?.toInt() ?? 0,
        videos: (j['videos'] as List? ?? [])
            .map((e) => VideoItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        duplicateGroups: (j['duplicateGroups'] as List? ?? [])
            .map((e) => VideoGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        similarGroups: (j['similarGroups'] as List? ?? [])
            .map((e) => VideoGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        blurryVideos: (j['blurryVideos'] as List? ?? [])
            .map((e) => VideoItem.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Live progress emitted during a video scan.
class VideoScanProgress {
  final String phase; // indexing | analyzing | checking_duplicates | analyzing_similarity
  final int processed;
  final int total;
  final String? currentFile;
  final double elapsedSeconds;
  final double remainingSeconds;
  final String? message;
  final int blurryFound;
  final int found; // videos discovered so far during indexing
  final int scanned; // folders scanned so far during indexing
  final int items; // total entries examined so far during indexing

  const VideoScanProgress({
    required this.phase,
    this.processed = 0,
    this.total = 0,
    this.currentFile,
    this.elapsedSeconds = 0,
    this.remainingSeconds = 0,
    this.message,
    this.blurryFound = 0,
    this.found = 0,
    this.scanned = 0,
    this.items = 0,
  });

  double get fraction => total > 0 ? (processed / total).clamp(0, 1) : 0;
  bool get isAnalyzing => phase == 'analyzing';

  /// A human-friendly phase headline for the progress screen.
  String get phaseLabel {
    switch (phase) {
      case 'indexing':
        return 'Finding videos…';
      case 'analyzing':
        return 'Analyzing metadata & previews…';
      case 'checking_duplicates':
        return 'Checking duplicates…';
      case 'analyzing_similarity':
        return 'Analyzing similarity…';
      default:
        return message ?? 'Working…';
    }
  }

  factory VideoScanProgress.fromJson(Map<String, dynamic> j) => VideoScanProgress(
        phase: j['phase'] as String? ?? 'analyzing',
        processed: (j['processed'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        currentFile: j['currentFile'] as String?,
        elapsedSeconds: (j['elapsedSeconds'] as num?)?.toDouble() ?? 0,
        remainingSeconds: (j['remainingSeconds'] as num?)?.toDouble() ?? 0,
        message: j['message'] as String?,
        blurryFound: (j['blurryFound'] as num?)?.toInt() ?? 0,
        found: (j['found'] as num?)?.toInt() ?? 0,
        scanned: (j['scanned'] as num?)?.toInt() ?? 0,
        items: (j['items'] as num?)?.toInt() ?? 0,
      );
}
