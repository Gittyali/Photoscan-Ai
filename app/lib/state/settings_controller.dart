import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/app_settings.dart';
import '../engine/engine_client.dart';

/// Loads/persists [AppSettings] via SharedPreferences (fully local).
class SettingsController extends StateNotifier<AppSettings> {
  SettingsController(this._prefs) : super(_load(_prefs));

  final SharedPreferences _prefs;
  static const _key = 'app_settings';

  static AppSettings _load(SharedPreferences prefs) {
    final raw = prefs.getString(_key);
    if (raw == null) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> _persist(AppSettings next) async {
    state = next;
    await _prefs.setString(_key, jsonEncode(next.toJson()));
  }

  void setThemeMode(ThemeMode mode) => _persist(state.copyWith(themeMode: mode));
  void setDeleteMode(DeleteMode mode) =>
      _persist(state.copyWith(deleteMode: mode));
  void setBlurSensitivity(Sensitivity s) =>
      _persist(state.copyWith(blurSensitivity: s));
  void setSimilarSensitivity(Sensitivity s) =>
      _persist(state.copyWith(similarSensitivity: s));
  void setDetectDuplicates(bool v) =>
      _persist(state.copyWith(detectDuplicates: v));
  void setDetectBlurry(bool v) => _persist(state.copyWith(detectBlurry: v));
  void setDetectSimilar(bool v) => _persist(state.copyWith(detectSimilar: v));

  // ---- VideoScan preferences ----
  void setIncludeSubfolders(bool v) =>
      _persist(state.copyWith(includeSubfolders: v));
  void setPreviewVolume(double v) =>
      _persist(state.copyWith(previewVolume: v.clamp(0.0, 1.0)));
  void setVideoThumbSize(VideoThumbSize s) =>
      _persist(state.copyWith(videoThumbSize: s));
}

/// Overridden in main() once SharedPreferences has loaded.
final sharedPrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('sharedPrefsProvider must be overridden'),
);

final settingsProvider =
    StateNotifierProvider<SettingsController, AppSettings>((ref) {
  return SettingsController(ref.watch(sharedPrefsProvider));
});
