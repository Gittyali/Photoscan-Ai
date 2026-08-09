import 'package:flutter/material.dart';

import '../../engine/engine_client.dart';

/// User preferences. Persisted locally; nothing is ever sent anywhere.
enum Sensitivity { low, medium, high }

extension SensitivityLabel on Sensitivity {
  String get label => switch (this) {
        Sensitivity.low => 'Relaxed',
        Sensitivity.medium => 'Balanced',
        Sensitivity.high => 'Aggressive',
      };
  String get wire => name; // low | medium | high
}

/// Thumbnail sizing for the video grid.
enum VideoThumbSize { small, medium, large }

extension VideoThumbSizeInfo on VideoThumbSize {
  String get label => switch (this) {
        VideoThumbSize.small => 'Small',
        VideoThumbSize.medium => 'Medium',
        VideoThumbSize.large => 'Large',
      };

  /// Target tile width (px) for the responsive grid.
  double get tileWidth => switch (this) {
        VideoThumbSize.small => 180,
        VideoThumbSize.medium => 240,
        VideoThumbSize.large => 320,
      };
}

@immutable
class AppSettings {
  final ThemeMode themeMode;
  final DeleteMode deleteMode;
  final Sensitivity blurSensitivity;
  final Sensitivity similarSensitivity;
  final bool detectDuplicates;
  final bool detectBlurry;
  final bool detectSimilar;
  // ---- VideoScan preferences ----
  final bool includeSubfolders; // default OFF, per spec
  final double previewVolume; // 0..1, remembered hover-preview volume
  final VideoThumbSize videoThumbSize;

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.deleteMode = DeleteMode.recycleBin,
    this.blurSensitivity = Sensitivity.medium,
    this.similarSensitivity = Sensitivity.medium,
    this.detectDuplicates = true,
    this.detectBlurry = true,
    this.detectSimilar = true,
    this.includeSubfolders = false,
    this.previewVolume = 0.6,
    this.videoThumbSize = VideoThumbSize.medium,
  });

  Map<String, dynamic> toScanOptions() => {
        'blurSensitivity': blurSensitivity.wire,
        'similarSensitivity': similarSensitivity.wire,
        'detectDuplicates': detectDuplicates,
        'detectBlurry': detectBlurry,
        'detectSimilar': detectSimilar,
      };

  /// Options for the VideoScan engine command. Shares the detection sensitivity
  /// preferences; adds the include-subfolders choice.
  Map<String, dynamic> toVideoScanOptions() => {
        'includeSubfolders': includeSubfolders,
        'blurSensitivity': blurSensitivity.wire,
        'similarSensitivity': similarSensitivity.wire,
        'detectDuplicates': detectDuplicates,
        'detectBlurry': detectBlurry,
        'detectSimilar': detectSimilar,
      };

  AppSettings copyWith({
    ThemeMode? themeMode,
    DeleteMode? deleteMode,
    Sensitivity? blurSensitivity,
    Sensitivity? similarSensitivity,
    bool? detectDuplicates,
    bool? detectBlurry,
    bool? detectSimilar,
    bool? includeSubfolders,
    double? previewVolume,
    VideoThumbSize? videoThumbSize,
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        deleteMode: deleteMode ?? this.deleteMode,
        blurSensitivity: blurSensitivity ?? this.blurSensitivity,
        similarSensitivity: similarSensitivity ?? this.similarSensitivity,
        detectDuplicates: detectDuplicates ?? this.detectDuplicates,
        detectBlurry: detectBlurry ?? this.detectBlurry,
        detectSimilar: detectSimilar ?? this.detectSimilar,
        includeSubfolders: includeSubfolders ?? this.includeSubfolders,
        previewVolume: previewVolume ?? this.previewVolume,
        videoThumbSize: videoThumbSize ?? this.videoThumbSize,
      );

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'deleteMode': deleteMode.name,
        'blurSensitivity': blurSensitivity.name,
        'similarSensitivity': similarSensitivity.name,
        'detectDuplicates': detectDuplicates,
        'detectBlurry': detectBlurry,
        'detectSimilar': detectSimilar,
        'includeSubfolders': includeSubfolders,
        'previewVolume': previewVolume,
        'videoThumbSize': videoThumbSize.name,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        themeMode: ThemeMode.values.byName(j['themeMode'] ?? 'system'),
        deleteMode: DeleteMode.values.byName(j['deleteMode'] ?? 'recycleBin'),
        blurSensitivity:
            Sensitivity.values.byName(j['blurSensitivity'] ?? 'medium'),
        similarSensitivity:
            Sensitivity.values.byName(j['similarSensitivity'] ?? 'medium'),
        detectDuplicates: j['detectDuplicates'] ?? true,
        detectBlurry: j['detectBlurry'] ?? true,
        detectSimilar: j['detectSimilar'] ?? true,
        includeSubfolders: j['includeSubfolders'] ?? false,
        previewVolume: (j['previewVolume'] as num?)?.toDouble() ?? 0.6,
        videoThumbSize:
            VideoThumbSize.values.byName(j['videoThumbSize'] ?? 'medium'),
      );
}
