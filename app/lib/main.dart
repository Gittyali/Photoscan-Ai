import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'state/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialise the video backend (libmpv) for VideoScan playback/previews.
  MediaKit.ensureInitialized();

  // Frameless window with a custom Windows 11-style title bar.
  await windowManager.ensureInitialized();
  const windowOptions = WindowOptions(
    size: Size(1200, 820),
    minimumSize: Size(960, 660),
    center: true,
    backgroundColor: Colors.transparent,
    skipTaskbar: false,
    title: 'PhotoPilot AI',
    titleBarStyle: TitleBarStyle.hidden,
  );
  unawaitedShow(windowOptions);

  final prefs = await SharedPreferences.getInstance();

  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: const PhotoPilotApp(),
    ),
  );
}

/// Show the window once Flutter is ready to paint (avoids a white flash).
void unawaitedShow(WindowOptions options) {
  windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
}
