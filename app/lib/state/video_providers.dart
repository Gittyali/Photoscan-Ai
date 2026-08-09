import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which of the app's two top-level areas is showing.
enum AppMode { photo, video }

/// The active area (Photo Scan / Video Scan), toggled from the title bar.
final appModeProvider = StateProvider<AppMode>((ref) => AppMode.photo);

/// The folder chosen on the VideoScan home screen (null until chosen). Kept
/// separate from the photo [selectedFolderProvider] so the two areas never
/// clobber each other's selection.
final videoSelectedFolderProvider = StateProvider<String?>((ref) => null);
