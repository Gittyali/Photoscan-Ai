import 'dart:io';

/// Dart mirrors of the engine's data structures. Field names follow the JSON
/// exactly as the Python side emits it.

class Photo {
  final String path;
  final String name;
  final int sizeBytes;
  final int width;
  final int height;
  final double sharpness;
  final bool isBlurry;
  final bool isProtected;
  final String? error;

  const Photo({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.width,
    required this.height,
    required this.sharpness,
    required this.isBlurry,
    required this.isProtected,
    this.error,
  });

  bool get isReadable => error == null;
  String get resolutionLabel => width > 0 && height > 0 ? '$width × $height' : '—';
  String get folder => File(path).parent.path;

  factory Photo.fromJson(Map<String, dynamic> j) => Photo(
        path: j['path'] as String,
        name: j['name'] as String,
        sizeBytes: (j['size_bytes'] as num?)?.toInt() ?? 0,
        width: (j['width'] as num?)?.toInt() ?? 0,
        height: (j['height'] as num?)?.toInt() ?? 0,
        sharpness: (j['sharpness'] as num?)?.toDouble() ?? 0,
        isBlurry: j['is_blurry'] as bool? ?? false,
        isProtected: j['is_protected'] as bool? ?? false,
        error: j['error'] as String?,
      );

  Photo copyWith({bool? isProtected}) => Photo(
        path: path,
        name: name,
        sizeBytes: sizeBytes,
        width: width,
        height: height,
        sharpness: sharpness,
        isBlurry: isBlurry,
        isProtected: isProtected ?? this.isProtected,
        error: error,
      );
}

class DuplicateGroup {
  final String id;
  final List<Photo> photos;
  final String keepPath;
  final int recoverableBytes;

  const DuplicateGroup({
    required this.id,
    required this.photos,
    required this.keepPath,
    required this.recoverableBytes,
  });

  factory DuplicateGroup.fromJson(Map<String, dynamic> j) => DuplicateGroup(
        id: j['id'] as String,
        photos: (j['photos'] as List)
            .map((e) => Photo.fromJson(e as Map<String, dynamic>))
            .toList(),
        keepPath: j['keepPath'] as String,
        recoverableBytes: (j['recoverableBytes'] as num?)?.toInt() ?? 0,
      );
}

class SimilarGroup {
  final String id;
  final List<Photo> photos;
  final String bestPath;
  final int recoverableBytes;

  const SimilarGroup({
    required this.id,
    required this.photos,
    required this.bestPath,
    required this.recoverableBytes,
  });

  factory SimilarGroup.fromJson(Map<String, dynamic> j) => SimilarGroup(
        id: j['id'] as String,
        photos: (j['photos'] as List)
            .map((e) => Photo.fromJson(e as Map<String, dynamic>))
            .toList(),
        bestPath: j['bestPath'] as String,
        recoverableBytes: (j['recoverableBytes'] as num?)?.toInt() ?? 0,
      );
}

class ScanResult {
  final String root;
  final int totalPhotos;
  final int totalBytes;
  final List<DuplicateGroup> duplicateGroups;
  final List<SimilarGroup> similarGroups;
  final List<Photo> blurryPhotos;
  final int errorFiles;

  const ScanResult({
    required this.root,
    required this.totalPhotos,
    required this.totalBytes,
    required this.duplicateGroups,
    required this.similarGroups,
    required this.blurryPhotos,
    required this.errorFiles,
  });

  /// Number of *removable* duplicate copies (excludes the one kept per group).
  int get duplicateCount =>
      duplicateGroups.fold(0, (sum, g) => sum + (g.photos.length - 1));

  int get similarGroupCount => similarGroups.length;
  int get blurryCount => blurryPhotos.length;

  /// Storage that can be recovered right now (exact duplicate copies).
  int get recoverableBytes =>
      duplicateGroups.fold(0, (sum, g) => sum + g.recoverableBytes);

  /// Additional storage available if the user also clears similar photos.
  int get potentialSimilarBytes =>
      similarGroups.fold(0, (sum, g) => sum + g.recoverableBytes);

  factory ScanResult.fromJson(Map<String, dynamic> j) => ScanResult(
        root: j['root'] as String,
        totalPhotos: (j['totalPhotos'] as num?)?.toInt() ?? 0,
        totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
        errorFiles: (j['errorFiles'] as num?)?.toInt() ?? 0,
        duplicateGroups: (j['duplicateGroups'] as List? ?? [])
            .map((e) => DuplicateGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        similarGroups: (j['similarGroups'] as List? ?? [])
            .map((e) => SimilarGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        blurryPhotos: (j['blurryPhotos'] as List? ?? [])
            .map((e) => Photo.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Live progress emitted during a scan.
class ScanProgress {
  final String phase; // indexing | scanning | grouping
  final int processed;
  final int total;
  final String? currentFile;
  final double elapsedSeconds;
  final double remainingSeconds;
  final String? message;
  final int duplicatesFound;
  final int blurryFound;
  final int recoverableBytes;

  const ScanProgress({
    required this.phase,
    this.processed = 0,
    this.total = 0,
    this.currentFile,
    this.elapsedSeconds = 0,
    this.remainingSeconds = 0,
    this.message,
    this.duplicatesFound = 0,
    this.blurryFound = 0,
    this.recoverableBytes = 0,
  });

  double get fraction => total > 0 ? (processed / total).clamp(0, 1) : 0;
  bool get isScanning => phase == 'scanning';

  factory ScanProgress.fromJson(Map<String, dynamic> j) => ScanProgress(
        phase: j['phase'] as String? ?? 'scanning',
        processed: (j['processed'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        currentFile: j['currentFile'] as String?,
        elapsedSeconds: (j['elapsedSeconds'] as num?)?.toDouble() ?? 0,
        remainingSeconds: (j['remainingSeconds'] as num?)?.toDouble() ?? 0,
        message: j['message'] as String?,
        duplicatesFound: (j['duplicatesFound'] as num?)?.toInt() ?? 0,
        blurryFound: (j['blurryFound'] as num?)?.toInt() ?? 0,
        recoverableBytes: (j['recoverableBytes'] as num?)?.toInt() ?? 0,
      );
}

class RecoveryItem {
  final String id;
  final String originalPath;
  final String? storedPath;
  final String mode;
  final int sizeBytes;
  final double deletedAt;

  const RecoveryItem({
    required this.id,
    required this.originalPath,
    required this.storedPath,
    required this.mode,
    required this.sizeBytes,
    required this.deletedAt,
  });

  String get name => originalPath.split(Platform.pathSeparator).last;
  bool get inRecycleBin => storedPath == null;

  factory RecoveryItem.fromJson(Map<String, dynamic> j) => RecoveryItem(
        id: j['id'] as String,
        originalPath: j['originalPath'] as String,
        storedPath: j['storedPath'] as String?,
        mode: j['mode'] as String? ?? 'recovery_bin',
        sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
        deletedAt: (j['deletedAt'] as num?)?.toDouble() ?? 0,
      );
}

/// Report returned by a delete operation.
class DeleteReport {
  final List<String> deleted;
  final List<String> refusedProtected;
  final int freedBytes;
  final List<Map<String, dynamic>> failed;

  /// Where files actually landed: any of 'recycle_bin', 'recovery_bin',
  /// 'permanent'. May contain more than one if a fallback occurred.
  final List<String> destinations;

  const DeleteReport({
    required this.deleted,
    required this.refusedProtected,
    required this.freedBytes,
    required this.failed,
    required this.destinations,
  });

  bool get wentToRecycleBin => destinations.contains('recycle_bin');
  bool get wentToRecoveryBin => destinations.contains('recovery_bin');

  /// Plain-language description of the true destination.
  String get destinationLabel {
    final toRecycle = wentToRecycleBin;
    final toRecovery = wentToRecoveryBin;
    if (destinations.contains('permanent')) return 'deleted permanently';
    if (toRecycle && toRecovery) return 'the Recycle Bin and app Recovery Bin';
    if (toRecycle) return 'the Windows Recycle Bin';
    if (toRecovery) return 'the app Recovery Bin';
    return 'the bin';
  }

  factory DeleteReport.fromJson(Map<String, dynamic> j) => DeleteReport(
        deleted: (j['deleted'] as List? ?? []).cast<String>(),
        refusedProtected: (j['refusedProtected'] as List? ?? []).cast<String>(),
        freedBytes: (j['freedBytes'] as num?)?.toInt() ?? 0,
        failed: (j['failed'] as List? ?? [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList(),
        destinations: (j['destinations'] as List? ?? []).cast<String>(),
      );
}
