import 'package:flutter/material.dart';

/// Central palette for PhotoPilot AI.
///
/// The look is Windows 11 / Fluent-inspired with a calm, professional feel:
/// soft neutral surfaces, a single confident accent, and gentle elevation.
/// Every colour has a light and dark variant so the app looks native in both.
class AppColors {
  AppColors._();

  // Brand accent — a friendly, trustworthy blue.
  static const Color accent = Color(0xFF3B82F6);
  static const Color accentPressed = Color(0xFF2563EB);
  static const Color accentSoft = Color(0xFFEAF2FF);

  // Semantic colours (shared).
  static const Color success = Color(0xFF16A34A);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);
  static const Color dangerSoft = Color(0xFFFEECEC);

  // ---- Light ----
  static const Color lightBackground = Color(0xFFF5F6F8);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceAlt = Color(0xFFF0F1F4);
  static const Color lightBorder = Color(0xFFE3E5EA);
  static const Color lightTextPrimary = Color(0xFF1A1C1E);
  static const Color lightTextSecondary = Color(0xFF5C6169);

  // ---- Dark ----
  static const Color darkBackground = Color(0xFF16181C);
  static const Color darkSurface = Color(0xFF202329);
  static const Color darkSurfaceAlt = Color(0xFF272B32);
  static const Color darkBorder = Color(0xFF33373F);
  static const Color darkTextPrimary = Color(0xFFF3F4F6);
  static const Color darkTextSecondary = Color(0xFF9AA1AB);
}
