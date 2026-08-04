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

@immutable
class AppSettings {
  final ThemeMode themeMode;
  final DeleteMode deleteMode;
  final Sensitivity blurSensitivity;
  final Sensitivity similarSensitivity;
  final bool detectDuplicates;
  final bool detectBlurry;
  final bool detectSimilar;

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.deleteMode = DeleteMode.recycleBin,
    this.blurSensitivity = Sensitivity.medium,
    this.similarSensitivity = Sensitivity.medium,
    this.detectDuplicates = true,
    this.detectBlurry = true,
    this.detectSimilar = true,
  });

  Map<String, dynamic> toScanOptions() => {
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
  }) =>
      AppSettings(
        themeMode: themeMode ?? this.themeMode,
        deleteMode: deleteMode ?? this.deleteMode,
        blurSensitivity: blurSensitivity ?? this.blurSensitivity,
        similarSensitivity: similarSensitivity ?? this.similarSensitivity,
        detectDuplicates: detectDuplicates ?? this.detectDuplicates,
        detectBlurry: detectBlurry ?? this.detectBlurry,
        detectSimilar: detectSimilar ?? this.detectSimilar,
      );

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'deleteMode': deleteMode.name,
        'blurSensitivity': blurSensitivity.name,
        'similarSensitivity': similarSensitivity.name,
        'detectDuplicates': detectDuplicates,
        'detectBlurry': detectBlurry,
        'detectSimilar': detectSimilar,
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
      );
}
