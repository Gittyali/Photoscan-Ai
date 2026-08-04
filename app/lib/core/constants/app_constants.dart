import 'package:flutter/widgets.dart';

/// App-wide constants and copy. All user-facing strings live here so the app
/// speaks plain, non-technical language everywhere.
class AppConstants {
  AppConstants._();

  static const String appName = 'PhotoPilot AI';
  static const String tagline = 'Clean up your photos, privately.';

  // Supported formats (mirror of the engine's list) — for display only.
  static const List<String> supportedFormats = [
    'JPG',
    'JPEG',
    'PNG',
    'WEBP',
    'BMP',
    'HEIC',
  ];

  // Layout.
  static const double maxContentWidth = 1180;
  static const Duration fastAnim = Duration(milliseconds: 180);
  static const Duration mediumAnim = Duration(milliseconds: 280);
  static const EdgeInsets pagePadding = EdgeInsets.all(32);
}
