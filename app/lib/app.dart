import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/root_gate.dart';
import 'state/settings_controller.dart';

/// Root application widget. Wires theming (with live light/dark switching) and
/// hands off to [RootGate], which starts the engine before showing the UI.
class PhotoPilotApp extends ConsumerWidget {
  const PhotoPilotApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: const RootGate(),
    );
  }
}
